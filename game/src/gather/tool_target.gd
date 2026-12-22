class_name ToolTarget
extends Node
## Marks its parent collision object as something a tool swing can strike
## (14 §2, Q-254): the node tool class it needs (as nodes.json tool_class)
## and the minimum tool tier. Swings find it through the parent's metadata
## and announce each damaging hit with `struck`; resource nodes and trees
## turn that into damage.

## A damaging hit of `power` from a hitter at `from` (its eye).
signal struck(power: float, from: Vector3)

const META := &"tool_target"

## The node tool class: hand, chop, mine, cut, hammer or dig.
@export var tool_class: StringName = &"hand"
## The tool tier needed.
@export var min_tier := 0
## -> what it is and how much life it has left, {"name_key", "left" (0..1)},
## or {} when it has none to show.
var about := func() -> Dictionary: return {}


func _enter_tree() -> void:
	get_parent().set_meta(META, self)


func _exit_tree() -> void:
	if get_parent().get_meta(META, null) == self:
		get_parent().remove_meta(META)


## The ToolTarget of `collider`, or null.
static func of(collider: Object) -> ToolTarget:
	if collider == null or not collider.has_meta(META):
		return null
	return collider.get_meta(META) as ToolTarget
