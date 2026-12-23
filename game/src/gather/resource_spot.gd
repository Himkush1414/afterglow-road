class_name ResourceSpot
extends StaticBody3D
## One place to gather at (ResourceSpots makes and frees them): what it looks
## like full and gathered, its interactable and what a tool can strike. Soft
## spots (plants, things lying about) do not stop a walker.

## Solid spots are on the layer of the trunks, soft ones on one that only
## looks and swings find.
const SOLID_LAYER := 5
const SOFT_LAYER := 4

var field: ResourceSpots
## Key in the field's records, and the entry of its kind.
var id := ""
var kind := {}
var full: Node3D
## What stays when nothing is left (null: nothing).
var left: Node3D
var interactable: Interactable
var target: ToolTarget

var _shape := CollisionShape3D.new()
var _middle := Vector3.ZERO


## Builds the body for `spot_id` of `owner_field`: `box` around the middle of
## what is seen, or `hull` in its place for solid ones.
func setup(
	owner_field: ResourceSpots,
	spot_id: String,
	of_kind: Dictionary,
	box: AABB,
	hull: Shape3D = null
) -> void:
	field = owner_field
	id = spot_id
	kind = of_kind
	collision_layer = 1 << ((SOLID_LAYER if kind.solid else SOFT_LAYER) - 1)
	collision_mask = 0
	var b := BoxShape3D.new()
	b.size = box.size.max(Vector3.ONE * 0.16)
	_shape.shape = b
	_shape.position = box.get_center()
	if hull != null:
		_shape.shape = hull
		_shape.position = Vector3.ZERO
	_middle = box.get_center()
	add_child(_shape)
	target = ToolTarget.new()
	target.tool_class = kind.tool_class
	target.min_tier = kind.min_tier
	if not kind.by_hand:
		target.about = func() -> Dictionary:
			return {"name_key": kind.name_key, "left": field.left_of(id, kind)}
	target.struck.connect(func(power: float, _from: Vector3) -> void: field.strike(self, power))
	add_child(target)
	if kind.by_hand:
		interactable = Interactable.new()
		interactable.name_key = kind.name_key
		interactable.primary_key = kind.prompt
		interactable.priority = Interactable.PRIORITY_ITEM
		add_child(interactable)


## The middle of what is seen, global.
func middle() -> Vector3:
	return global_transform * _middle


## The player's hand takes what is here (called by the reach at its end).
func gather() -> void:
	field.strike(self, INF)


## Shows it full or gathered.
func show_state(there: bool) -> void:
	if full != null:
		full.visible = there
	if left != null:
		left.visible = not there
	if interactable != null:
		interactable.enabled = there
	_shape.disabled = not there
