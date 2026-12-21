class_name Placement
extends Node3D
## Placement ghost of a held item (12 §4): where the view ray meets a surface
## within reach, resting on its base and aligned to the surface normal,
## turned in `place_step_deg` steps. Invalid with a reason (a ui.csv key)
## when out of reach, steeper than `place_slope_deg`, in water, or when its
## box (mesh bounds, slightly smaller, lifted 1 cm) touches a body. Numbers:
## the "handling" tuning group and the interaction reach.

const GHOST_SHADER := preload("res://shaders/ghost.gdshader")
const VALID_COLOUR := Color(0.3, 1.0, 0.4)
const INVALID_COLOUR := Color(1.0, 0.25, 0.2)
## Lift and shrink of the overlap box, so resting on the surface is no overlap.
const LIFT_M := 0.01
const SHRINK := 0.98

var ghost: Node3D
var valid := false
## ui.csv key of the reason when invalid ("" when valid).
var reason := ""
## Turn about the surface normal, radians.
var yaw := 0.0
var pose := Transform3D.IDENTITY
## Bodies the ray and the overlap test ignore (the player's own).
var exclude: Array[RID] = []
## Water query: an object with depth_at(pos), or null.
var water: Object = null

var _material := ShaderMaterial.new()
var _bounds := AABB()
var _box := BoxShape3D.new()
var _slope_deg := 30.0
var _step_deg := 15.0
var _reach_m := 2.5


## Shows the ghost of `item`; `handling`: the "handling" tuning group.
func start(item: ItemDef, handling: Dictionary, reach_m: float) -> void:
	stop()
	_slope_deg = float(handling.get("place_slope_deg", 30.0))
	_step_deg = float(handling.get("place_step_deg", 15.0))
	_reach_m = reach_m
	_material.shader = GHOST_SHADER
	ghost = WorldItem.visual_of(item)
	add_child(ghost)
	ghost.top_level = true
	_bounds = WorldItem.bounds_of(ghost)
	_box.size = (_bounds.size * SHRINK).max(Vector3.ONE * 0.005)
	cover(ghost, _material)
	yaw = 0.0
	valid = false


## Draws every mesh at or below `root` with `material`.
static func cover(root: Node3D, material: Material) -> void:
	for n: Node in [root] + root.find_children("*", "MeshInstance3D", true, false):
		if n is MeshInstance3D:
			(n as MeshInstance3D).material_override = material


func stop() -> void:
	if ghost != null:
		ghost.queue_free()
	ghost = null
	valid = false


## Turns the ghost by `steps` rotate steps.
func rotate_steps(steps: int) -> void:
	yaw = wrapf(yaw + deg_to_rad(_step_deg) * steps, -PI, PI)


## Places the ghost for an eye at `origin` looking along `dir` (unit) in
## `space` (call in a physics tick) and sets valid / reason / pose.
func update(space: PhysicsDirectSpaceState3D, origin: Vector3, dir: Vector3) -> void:
	if ghost == null:
		return
	var ray := PhysicsRayQueryParameters3D.create(origin, origin + dir * _reach_m)
	ray.exclude = exclude
	var hit := space.intersect_ray(ray)
	if hit.is_empty():
		_mark(false, "ghost.reach")
		ghost.visible = false
		return
	ghost.visible = true
	var normal: Vector3 = hit.normal
	var up := normal if normal.angle_to(Vector3.UP) <= deg_to_rad(89.0) else Vector3.UP
	var basis := _basis_on(up)
	# the ghost's base (lowest bound) on the hit point
	pose = Transform3D(basis, hit.position - basis * Vector3(0.0, _bounds.position.y, 0.0))
	ghost.global_transform = pose
	if rad_to_deg(normal.angle_to(Vector3.UP)) > _slope_deg:
		_mark(false, "ghost.steep")
	elif water != null and float(water.call(&"depth_at", hit.position)) > 0.0:
		_mark(false, "ghost.water")
	elif _overlaps(space):
		_mark(false, "ghost.blocked")
	else:
		_mark(true, "")


## A basis whose y is `up`, turned by `yaw` about it.
func _basis_on(up: Vector3) -> Basis:
	var fwd := Vector3.FORWARD.rotated(Vector3.UP, yaw)
	fwd = (fwd - up * fwd.dot(up)).normalized()
	if fwd.length() < 1e-4:
		fwd = Vector3.FORWARD
	var right := fwd.cross(up).normalized()
	return Basis(right, up, -fwd).orthonormalized()


func _overlaps(space: PhysicsDirectSpaceState3D) -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _box
	var centre := pose * _bounds.get_center() + pose.basis.y * LIFT_M
	q.transform = Transform3D(pose.basis, centre)
	q.exclude = exclude
	return not space.intersect_shape(q, 1).is_empty()


func _mark(ok: bool, why: String) -> void:
	valid = ok
	reason = why
	_material.set_shader_parameter(&"colour", VALID_COLOUR if ok else INVALID_COLOUR)
