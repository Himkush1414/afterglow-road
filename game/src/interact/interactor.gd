class_name Interactor
extends Node
## Picks the one Interactable in focus (12 §2, 07 §3.3): a sphere swept from
## the eye along the view for `reach_m` collects the interactables it
## touches; the highest priority wins, then the nearest. Anything farther
## than one radius behind the first body on the thin view ray is hidden.
## No focus while `blocked` (full-screen UI, cutscene, swimming with both
## hands busy: set by the owner). Radius: desktop or phone value; on a phone
## a player-set aim assist (> 0) replaces it, clamped to its range.
## Numbers: the "interaction" tuning group.

signal focus_changed(old: Interactable, new: Interactable)

const KEYS: Array[String] = [
	"reach_m", "radius_desktop_m", "radius_phone_m", "aim_assist_min_m", "aim_assist_max_m"
]
## Most bodies one sweep steps through.
const MAX_HITS := 8
## So far behind the first touch the sweep looks what it met.
const TOUCH_M := 0.01

var errors: PackedStringArray = []
var focused: Interactable
var blocked := false
var reach_m := 0.0
var radius_m := 0.0
## Bodies the casts ignore (the player's own).
var exclude: Array[RID] = []
## The intent to hold down where no interactable has one, or &"" (buildings).
var hold_else: Callable = func() -> StringName: return &""

var _query := PhysicsShapeQueryParameters3D.new()
var _sphere := SphereShape3D.new()


## Reads `cfg` (the "interaction" tuning group); `phone`: the phone radius
## and aim assist apply; `aim_assist`: the player's setting in metres
## (0 = the platform value). False with `errors`.
func setup(cfg: Dictionary, phone: bool, aim_assist: float) -> bool:
	errors.clear()
	for key in KEYS:
		if not cfg.has(key):
			errors.append("interaction: missing %s" % key)
	if not errors.is_empty():
		return false
	reach_m = float(cfg.reach_m)
	radius_m = float(cfg.radius_desktop_m)
	if phone:
		radius_m = float(cfg.radius_phone_m)
		if aim_assist > 0.0:
			radius_m = clampf(aim_assist, float(cfg.aim_assist_min_m), float(cfg.aim_assist_max_m))
	_sphere.radius = radius_m
	_query.shape = _sphere
	_query.collide_with_areas = true
	return true


## Picks the focus for an eye at `origin` looking along `dir` (unit) in
## `space` (call in a physics tick); emits focus_changed when it changes
## (also when the focused object was freed: old is then null).
func update(space: PhysicsDirectSpaceState3D, origin: Vector3, dir: Vector3) -> void:
	var best: Interactable = null if blocked else pick(space, origin, dir)
	if not is_instance_valid(focused):
		focused = null  # freed while focused: the change reports no old focus
	if best != focused:
		var old := focused
		if old != null:
			old.set_focused(false)
		focused = best
		if best != null:
			best.set_focused(true)
		focus_changed.emit(old, best)


## The intent to hold down for what is in focus, or &"".
func hold_here() -> StringName:
	if is_instance_valid(focused) and focused.hold_key != "":
		return focused.hold_intent
	return hold_else.call()


## The interactable the rules pick, or null (see the file comment).
func pick(space: PhysicsDirectSpaceState3D, origin: Vector3, dir: Vector3) -> Interactable:
	var ray := PhysicsRayQueryParameters3D.create(origin, origin + dir * reach_m)
	ray.exclude = exclude
	var hit := space.intersect_ray(ray)
	var limit := reach_m
	if not hit.is_empty():
		limit = minf(reach_m, origin.distance_to(hit.position) + radius_m)
	var skip: Array[RID] = exclude.duplicate()
	var best: Interactable = null
	var best_d := INF
	for i in MAX_HITS:
		_query.transform = Transform3D(Basis.IDENTITY, origin)
		_query.motion = dir * reach_m
		_query.exclude = skip
		var part := space.cast_motion(_query)
		if part.is_empty() or part[1] >= 1.0:
			break
		var d := part[1] * reach_m
		if d > limit:
			break
		# right at the first touch the overlap may still be nothing: a bit deeper
		_query.transform = Transform3D(Basis.IDENTITY, origin + dir * (d + TOUCH_M))
		_query.motion = Vector3.ZERO
		var met := space.intersect_shape(_query, 1)
		if met.is_empty():
			break
		skip.append(met[0].rid)
		var it := Interactable.of(met[0].collider as Object)
		if it == null or not it.enabled:
			continue
		if best == null or it.priority > best.priority:
			best = it
			best_d = d
		elif it.priority == best.priority and d < best_d:
			best = it
			best_d = d
	return best
