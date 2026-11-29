class_name Interactable
extends Node
## Marks its parent collision object as something the player can focus and
## use (12 §2, 07 §3): the text keys of its name and actions, its focus
## priority and whether it can be focused now. The Interactor finds it
## through the parent's metadata.

## The focus state changed (outline and similar react to it).
signal focus_changed(focused: bool)

## Focus priorities (12 §2): an item wins over the surface it lies on, a
## fire over its fuel pieces.
const PRIORITY_SURFACE := 0
const PRIORITY_ITEM := 1
const PRIORITY_FIRE := 2
const META := &"interactable"

## Text key of the object's name.
@export var name_key := ""
## Text key of the tap action.
@export var primary_key := ""
## Text key of the hold action; empty when there is none.
@export var hold_key := ""
@export var priority := PRIORITY_SURFACE
@export var enabled := true

var focused := false


func _enter_tree() -> void:
	get_parent().set_meta(META, self)


func _exit_tree() -> void:
	if get_parent().get_meta(META, null) == self:
		get_parent().remove_meta(META)


## Sets the focus state; emits focus_changed when it changes.
func set_focused(on: bool) -> void:
	if on != focused:
		focused = on
		focus_changed.emit(on)


## The Interactable of `collider`, or null.
static func of(collider: Object) -> Interactable:
	if collider == null or not collider.has_meta(META):
		return null
	return collider.get_meta(META) as Interactable
