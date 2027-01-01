class_name Placement
extends Node3D
## Placement ghost of a held item (12 §4): where the view ray meets a surface
## within reach, resting on its base and aligned to the surface normal,
## turned in `place_step_deg` steps. Invalid with a reason (a ui.csv key)
## when out of reach, steeper than `place_slope_deg`, in water, or when its
## box (mesh bounds, slightly smaller, lifted 1 cm) touches a body. Numbers:
## the "handling" tuning group and the interaction reach. start_free shows
## something else in place of a held item: a piece to set up (Camp).

const NOWHERE := "ghost.needs_foundation"
const GHOST_SHADER := preload("res://shaders/ghost.gdshader")
const VALID_COLOUR := Color(0.3, 1.0, 0.4)
const INVALID_COLOUR := Color(1.0, 0.25, 0.2)
## Lift and shrink of the overlap box, so resting on the surface is no overlap.
const LIFT_M := 0.01
const SHRINK := 0.98
## A free piece may touch the uneven ground up to this height.
const FREE_LIFT_M := 0.3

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
## For a free piece: called with its place when it is put down.
var done := Callable()
## For a piece of a building: Callable(origin, end, hit, turns) -> [place,
## reason], or [] where nothing can go; it finds the place itself.
var snap := Callable()
## Told a free place, says why the piece cannot go there ("" when it can).
var refuses := Callable()
## What `reason` says while `snap` finds no place.
var nowhere := NOWHERE
## How often the ghost was turned (snapped pieces).
var turns := 0
## How often the one put down last was turned.
var last_turns := 0

var _material := ShaderMaterial.new()
var _bounds := AABB()
var _box := BoxShape3D.new()
var _slope_deg := 30.0
var _step_deg := 15.0
var _reach_m := 2.5
var _upright := false
var _lift_m := LIFT_M


## Shows the ghost of `item`; `handling`: the "handling" tuning group.
func start(item: ItemDef, handling: Dictionary, reach_m: float) -> void:
	stop()
	_slope_deg = float(handling.get("place_slope_deg", 30.0))
	_step_deg = float(handling.get("place_step_deg", 15.0))
	_reach_m = reach_m
	_show(WorldItem.visual_of(item))
	_box.size = (_bounds.size * SHRINK).max(Vector3.ONE * 0.005)


## Shows the ghost of the piece `look`; `rules`: size (Vector3), slope_deg,
## upright (else it lies on the slope), reach_m, step_deg, and optionally
## refuses (see there). `when_done` gets its place.
func start_free(look: Node3D, rules: Dictionary, when_done: Callable) -> void:
	stop()
	_slope_deg = rules.slope_deg
	_step_deg = rules.step_deg
	_reach_m = rules.reach_m
	_upright = rules.upright
	refuses = rules.get("refuses", Callable())
	_lift_m = FREE_LIFT_M
	done = when_done
	_show(look)
	_box.size = (_bounds.size * SHRINK - Vector3(0.0, FREE_LIFT_M, 0.0)).max(Vector3.ONE * 0.1)
	_bounds.position.y = 0.0  # what lies below its zero goes into the ground


## Shows the ghost of a piece `look` that goes where `find` says (see snap).
func start_snapped(look: Node3D, reach_m: float, find: Callable, when_done: Callable) -> void:
	stop()
	_reach_m = reach_m
	snap = find
	done = when_done
	_show(look)


func _show(look: Node3D) -> void:
	_material.shader = GHOST_SHADER
	ghost = look
	add_child(ghost)
	ghost.top_level = true
	_bounds = WorldItem.bounds_of(ghost)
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
	done = Callable()
	snap = Callable()
	refuses = Callable()
	nowhere = NOWHERE
	last_turns = turns
	turns = 0
	_upright = false
	_lift_m = LIFT_M


## Turns the ghost by `steps` rotate steps, clockwise seen from above.
func rotate_steps(steps: int) -> void:
	turns += steps
	yaw = wrapf(yaw - deg_to_rad(_step_deg) * steps, -PI, PI)


## Places the ghost for an eye at `origin` looking along `dir` (unit) in
## `space` (call in a physics tick) and sets valid / reason / pose.
func update(space: PhysicsDirectSpaceState3D, origin: Vector3, dir: Vector3) -> void:
	if ghost == null:
		return
	var ray := PhysicsRayQueryParameters3D.create(origin, origin + dir * _reach_m)
	ray.exclude = exclude
	var hit := space.intersect_ray(ray)
	if snap.is_valid():
		var end: Vector3 = hit.get("position", ray.to)
		var found: Array = snap.call(origin, end, not hit.is_empty(), turns)
		ghost.visible = not found.is_empty()
		if found.is_empty():
			_mark(false, nowhere)
			return
		pose = found[0]
		ghost.global_transform = pose
		_mark(found[1] == "", found[1])
		return
	if hit.is_empty():
		_mark(false, "ghost.reach")
		ghost.visible = false
		return
	ghost.visible = true
	var normal: Vector3 = hit.normal
	var up := normal if normal.angle_to(Vector3.UP) <= deg_to_rad(89.0) else Vector3.UP
	var basis := _basis_on(Vector3.UP if _upright else up)
	# the ghost's base (lowest bound) on the hit point
	pose = Transform3D(basis, hit.position - basis * Vector3(0.0, _bounds.position.y, 0.0))
	ghost.global_transform = pose
	if rad_to_deg(normal.angle_to(Vector3.UP)) > _slope_deg:
		_mark(false, "ghost.steep")
	elif _under_water(hit.position):
		_mark(false, "ghost.water")
	elif _overlaps(space):
		_mark(false, "ghost.blocked")
	else:
		var why: String = refuses.call(hit.position) if refuses.is_valid() else ""
		_mark(why == "", why)


## Whether water stands over `at` (not over a bridge, however deep the water
## below it).
func _under_water(at: Vector3) -> bool:
	if water == null or float(water.call(&"depth_at", at)) <= 0.0:
		return false
	return float(water.call(&"surface_y", at)) > at.y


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
	var middle := _bounds.get_center()
	if _lift_m > LIFT_M:
		middle.y = _box.size.y * 0.5
	var centre := pose * middle + pose.basis.y * _lift_m
	q.transform = Transform3D(pose.basis, centre)
	q.exclude = exclude
	return not space.intersect_shape(q, 1).is_empty()


func _mark(ok: bool, why: String) -> void:
	valid = ok
	reason = why
	_material.set_shader_parameter(&"colour", VALID_COLOUR if ok else INVALID_COLOUR)
