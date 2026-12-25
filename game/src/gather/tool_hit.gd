class_name ToolHit
extends RefCounted
## The hit test of a tool swing (10 §2 rule 7) at the swing's hit moment:
## the first solid body on the view line within `reach_m`; when nothing is on
## the line, the first one a sphere of `radius_m` along it touches (aim
## help for thin things). Areas never are. Numbers:
## the "gathering" tuning reach_m and hit_radius_m (Q-253).

## How far the sphere is pushed into what it touched, so that the contact
## query sees it (just touching, it often reports nothing).
const PUSH_M := 0.02
## Between two looks of a sweep.
const SWEEP_STEP_DEG := 12.0

var reach_m := 2.5
var radius_m := 0.15
## Bodies never hit (the player's own).
var exclude: Array[RID] = []

var _ray := PhysicsRayQueryParameters3D.new()
var _query := PhysicsShapeQueryParameters3D.new()
var _sphere := SphereShape3D.new()


func _init() -> void:
	_query.shape = _sphere
	_query.collide_with_areas = false


## Takes reach_m and hit_radius_m from the "gathering" tuning `cfg`.
func setup(cfg: Dictionary) -> void:
	reach_m = float(cfg.get("reach_m", reach_m))
	radius_m = float(cfg.get("hit_radius_m", radius_m))


## What a blade meets that sweeps `arc_deg` across the view of `eye`: one
## result of `cast` for each body.
func sweep(space: PhysicsDirectSpaceState3D, eye: Transform3D, arc_deg: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seen := {}
	var n := ceili(arc_deg / SWEEP_STEP_DEG)
	for i in n + 1:
		var turn := deg_to_rad(arc_deg * (float(i) / n - 0.5))
		var found := cast(space, eye.origin, -eye.basis.z.rotated(eye.basis.y, turn))
		if not found.is_empty() and not seen.has(found.collider):
			seen[found.collider] = true
			out.append(found)
	return out


## The first body hit from `origin` along unit `dir` in `space` (call in a
## physics tick): {collider, point, normal, distance to the point}, or {}
## for a miss.
func cast(space: PhysicsDirectSpaceState3D, origin: Vector3, dir: Vector3) -> Dictionary:
	_ray.from = origin
	_ray.to = origin + dir * reach_m
	_ray.exclude = exclude
	var on_line := space.intersect_ray(_ray)
	if not on_line.is_empty():
		return {
			"collider": on_line.collider,
			"point": on_line.position,
			"normal": on_line.normal,
			"distance": origin.distance_to(on_line.position),
		}
	_sphere.radius = radius_m
	_query.exclude = exclude
	_query.transform = Transform3D(Basis.IDENTITY, origin)
	_query.motion = dir * reach_m
	var part := space.cast_motion(_query)
	if part.is_empty() or part[1] >= 1.0:
		return {}
	var d := part[1] * reach_m
	_query.transform = Transform3D(Basis.IDENTITY, origin + dir * (d + PUSH_M))
	_query.motion = Vector3.ZERO
	var info := space.get_rest_info(_query)
	if info.is_empty():
		return {}
	return {
		"collider": instance_from_id(info.collider_id),
		"point": info.point,
		"normal": info.normal,
		"distance": origin.distance_to(info.point),
	}
