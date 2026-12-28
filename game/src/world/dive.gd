class_name Dive
extends MeshInstance3D
## What the water does to the view while the camera is under its surface.

const SHADER := "res://shaders/dive.gdshader"
## Shown from this far under the surface, metres.
const UNDER_M := 0.02
## Drawn after the water and all else that lets light through.
const PRIORITY := 100

var _water: Water
var _look := ShaderMaterial.new()


func _init(water: Water) -> void:
	_water = water
	name = "Dive"
	mesh = QuadMesh.new()
	_look.shader = load(SHADER)
	_look.render_priority = PRIORITY
	material_override = _look
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 16384.0
	visible = false


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		look_from(cam.global_position)


## Shows or hides the sheet for an eye at `eye`.
func look_from(eye: Vector3) -> void:
	var under := _water.surface_y(eye) - eye.y
	visible = under > UNDER_M
	if visible:
		global_position = eye
		_look.set_shader_parameter("eye_depth", under)
