class_name ToolHit
extends RefCounted
## The hit test of a tool swing (10 §2 rule 7): a sphere of `radius_m`
## cast from the eye along the view for `reach_m` at the swing's hit
## moment; the first solid body it touches is hit. Areas never are. Numbers:
## the "gathering" tuning reach_m and hit_radius_m (Q-253).

var reach_m := 2.5
var radius_m := 0.15
## Bodies never hit (the player's own).
var exclude: Array[RID] = []

var _query := PhysicsShapeQueryParameters3D.new()
var _sphere := SphereShape3D.new()


func _init() -> void:
	_query.shape = _sphere
	_query.collide_with_areas = false


## Takes reach_m and hit_radius_m from the "gathering" tuning `cfg`.
func setup(cfg: Dictionary) -> void:
	reach_m = float(cfg.get("reach_m", reach_m))
	radius_m = float(cfg.get("hit_radius_m", radius_m))


## The first body hit from `origin` along unit `dir` in `space` (call in a
## physics tick): {collider, point, distance}, or {} for a miss.
func cast(space: PhysicsDirectSpaceState3D, origin: Vector3, dir: Vector3) -> Dictionary:
	_sphere.radius = radius_m
	_query.exclude = exclude
	_query.transform = Transform3D(Basis.IDENTITY, origin)
	_query.motion = dir * reach_m
	var part := space.cast_motion(_query)
	if part.is_empty() or part[1] >= 1.0:
		return {}
	var d := part[1] * reach_m
	_query.transform = Transform3D(Basis.IDENTITY, origin + dir * d)
	_query.motion = Vector3.ZERO
	var info := space.get_rest_info(_query)
	if info.is_empty():
		return {}
	return {"collider": instance_from_id(info.collider_id), "point": info.point, "distance": d}
