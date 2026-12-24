class_name Flue
extends Node3D
## The way out for the smoke of a stone fireplace: pieces of flue stand on it
## until they reach over the roof above, and the smoke rises from the top.

## How far over the roof it reaches, and how high it can get (m).
const OVER_M := 0.7
const MOST_M := 9.0
## Layer 3: player pieces.
const ROOFS := 1 << 2
## The open hearth: half its width, its height and how deep it is from the
## front (m).
const HALF_W := 0.39
const OPEN_H := 0.78
const DEEP_M := 0.62

## Metres of flue on top of the fireplace.
var added_m := 0.0

var _base_m := 0.0
var _part_m := 0.0
var _smoke: Node3D
var _parts := MultiMeshInstance3D.new()
var _due := 0


## Stands on a fireplace `base_m` high; `part`: the mesh of one piece of flue,
## its foot at y = 0; `smoke`: what is moved to the top.
func setup(base_m: float, part: Mesh, smoke: Node3D) -> void:
	_base_m = base_m
	_part_m = part.get_aabb().end.y
	_smoke = smoke
	_parts.multimesh = MultiMesh.new()
	_parts.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_parts.multimesh.mesh = part
	add_child(_parts)
	look_up()


## The model of a piece's flue: beside its own, "<name>_flue_1.glb"; "" when
## the piece has none.
static func scene_of(def: PieceDef) -> String:
	var path := def.scene.trim_suffix("_1.glb") + "_flue_1.glb"
	return path if def.scene != "" and ResourceLoader.exists(path) else ""


## Looks for the roof again once the bodies have moved.
func look_up() -> void:
	_due = 2
	set_physics_process(true)


func _physics_process(_delta: float) -> void:
	_due -= 1
	if _due > 0:
		return
	set_physics_process(false)
	var foot := global_position + Vector3.UP * _base_m
	var ray := PhysicsRayQueryParameters3D.create(foot + Vector3.UP * MOST_M, foot, ROOFS)
	var body := get_parent() as CollisionObject3D
	if body != null:
		ray.exclude = [body.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	_reach((hit.position as Vector3).y - foot.y + OVER_M if not hit.is_empty() else 0.0)


func _reach(height_m: float) -> void:
	var n := ceili(height_m / _part_m) if height_m > 0.0 else 0
	added_m = n * _part_m
	_parts.multimesh.instance_count = n
	for i in n:
		var at := Vector3(0.0, _base_m + i * _part_m, 0.0)
		_parts.multimesh.set_instance_transform(i, Transform3D(Basis.IDENTITY, at))
	if _smoke != null:
		_smoke.position.y = _base_m + added_m


## What one bumps into: cheeks, back and breast of a fireplace of `size`, open
## toward +Z.
static func shapes(size: Vector3) -> Array[CollisionShape3D]:
	var out: Array[CollisionShape3D] = []
	var cheek := size.x * 0.5 - HALF_W
	var back := size.z - DEEP_M
	for s: float in [-1.0, 1.0]:
		var x := s * (HALF_W + cheek * 0.5)
		out.append(_box(Vector3(cheek, OPEN_H, size.z), Vector3(x, OPEN_H * 0.5, 0.0)))
	var z := (back - size.z) * 0.5
	out.append(_box(Vector3(HALF_W * 2.0, OPEN_H, back), Vector3(0.0, OPEN_H * 0.5, z)))
	var rest := size.y - OPEN_H
	out.append(_box(Vector3(size.x, rest, size.z), Vector3(0.0, OPEN_H + rest * 0.5, 0.0)))
	return out


static func _box(size: Vector3, middle: Vector3) -> CollisionShape3D:
	var shape := BoxShape3D.new()
	shape.size = size
	var node := CollisionShape3D.new()
	node.shape = shape
	node.position = middle
	return node
