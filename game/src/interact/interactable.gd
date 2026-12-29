class_name Interactable
extends Node
## Marks its parent collision object as something the player can focus and
## use (12 §2, 07 §3): the text keys of its name and actions, its focus
## priority and whether it can be focused now. The Interactor finds it
## through the parent's metadata. While focused, every mesh under the parent
## draws the focus overlay (desktop: rim; phone: pulse, Q-148); the meshes'
## own overlays come back afterwards.

## The focus state changed (outline and similar react to it).
signal focus_changed(focused: bool)

## Focus priorities (12 §2): an item wins over the surface it lies on, a
## fire over its fuel pieces.
const PRIORITY_SURFACE := 0
const PRIORITY_ITEM := 1
const PRIORITY_FIRE := 2
const META := &"interactable"
## Meta of a mesh that draws this material while focused, not the overlay
## (plants: the overlay would not bend with them in the wind).
const OWN_LOOK := &"focus_material"
const RIM_SHADER := preload("res://shaders/focus_rim.gdshader")
const PULSE_SHADER := preload("res://shaders/focus_pulse.gdshader")

## Phone highlight (pulse) instead of the desktop rim.
static var phone := OS.has_feature("mobile")
static var _materials := {}

## Text key of the object's name.
@export var name_key := ""
## Text key of the tap action.
@export var primary_key := ""
## Text key of the hold action; empty when there is none.
@export var hold_key := ""
## The action that is held for it.
@export var hold_intent := &"interact"
@export var priority := PRIORITY_SURFACE
@export var enabled := true

var focused := false

## MeshInstance3D -> its overlay (or own material) before the focus.
var _saved := {}


func _enter_tree() -> void:
	get_parent().set_meta(META, self)


func _exit_tree() -> void:
	_restore()
	if get_parent().get_meta(META, null) == self:
		get_parent().remove_meta(META)


## Sets the focus state and the overlay; emits focus_changed when it changes.
func set_focused(on: bool) -> void:
	if on == focused:
		return
	focused = on
	if on:
		var mat := highlight_material()
		for m: MeshInstance3D in get_parent().find_children("*", "MeshInstance3D", true, false):
			if m.has_meta(OWN_LOOK):
				_saved[m] = m.material_override
				m.material_override = m.get_meta(OWN_LOOK)
				continue
			if m.mesh is QuadMesh:  # a card of a flame or its haze has no outline
				continue
			_saved[m] = m.material_overlay
			m.material_overlay = mat
	else:
		_restore()
	focus_changed.emit(on)


## The shared overlay material for this platform.
static func highlight_material() -> ShaderMaterial:
	var key := "pulse" if phone else "rim"
	if not _materials.has(key):
		var mat := ShaderMaterial.new()
		mat.shader = PULSE_SHADER if phone else RIM_SHADER
		_materials[key] = mat
	return _materials[key]


func _restore() -> void:
	for key: Variant in _saved:
		if not is_instance_valid(key):  # a part that went away meanwhile
			continue
		var m: MeshInstance3D = key
		if m.has_meta(OWN_LOOK):
			m.material_override = _saved[key]
		else:
			m.material_overlay = _saved[key]
	_saved.clear()


## The Interactable of `collider`, or null.
static func of(collider: Object) -> Interactable:
	if collider == null or not collider.has_meta(META):
		return null
	return collider.get_meta(META) as Interactable
