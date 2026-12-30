class_name NearModels
extends Node
## Close-up models of landmarks that are loaded only while the eye is near: until
## then the entry's far model stands in from 0 m on. The far model also carries the
## solid shape, so nothing but the picture changes when one comes or goes.

const EVERY_S := 0.25
## Loaded from this many times "far_from_m" and metres more, dropped `KEEP_M` later.
const AHEAD := 1.3
const AHEAD_M := 60.0
const KEEP_M := 120.0

## {node, path, from_m, make: Callable(PackedScene) -> void, far: Array of the far
## model's meshes, asked, near: Array of what `make` added}
var _entries: Array[Dictionary] = []
var _wait_s := 0.0


## `make` puts the close-up model on `node` once it is loaded.
func add(node: Node3D, path: String, from_m: float, make: Callable) -> void:
	var one := {"node": node, "path": path, "from_m": from_m, "make": make}
	one.far = node.find_children("*", "MeshInstance3D", true, false)
	one.near = []
	one.asked = false
	_entries.append(one)
	_far_alone(one, true)


func _process(delta: float) -> void:
	_wait_s -= delta
	if _wait_s > 0.0:
		return
	_wait_s = EVERY_S
	var camera := get_viewport().get_camera_3d()
	if camera != null:
		look_from(camera.global_position)


## Asks for the models near `eye`, shows those that have come, drops the others.
func look_from(eye: Vector3) -> void:
	for one in _entries:
		var node := one.node as Node3D
		var far := node.global_position.distance_to(eye)
		var load_m: float = float(one.from_m) * AHEAD + AHEAD_M
		if not one.near.is_empty():
			if far > load_m + KEEP_M:
				_drop(one)
		elif one.asked:
			_take(one)
		elif far < load_m:
			one.asked = ResourceLoader.load_threaded_request(one.path) == OK


func _take(one: Dictionary) -> void:
	match ResourceLoader.load_threaded_get_status(one.path):
		ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return
		ResourceLoader.THREAD_LOAD_LOADED:
			var before := (one.node as Node3D).get_children()
			(one.make as Callable).call(ResourceLoader.load_threaded_get(one.path))
			for child: Node in (one.node as Node3D).get_children():
				if not before.has(child):
					one.near.append(child)
			_far_alone(one, one.near.is_empty())
	one.asked = false


func _drop(one: Dictionary) -> void:
	for child: Node in one.near:
		child.queue_free()
	one.near = []
	_far_alone(one, true)


## Alone, the far model is seen from 0 m on and casts its own shadow.
func _far_alone(one: Dictionary, alone: bool) -> void:
	var only := GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	for m: MeshInstance3D in one.far:
		if m.cast_shadow == only:
			m.visible = not alone
		else:
			m.visibility_range_begin = 0.0 if alone else float(one.from_m)
			m.visibility_range_begin_margin = 0.0 if alone else float(one.from_m) * Landmarks.HOLD
