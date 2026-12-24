class_name PieceShapes
extends RefCounted
## What of a building piece one bumps into and walks on (16 §3): boxes in the
## piece's own frame (Structure.place), made from its slot, size and opening.

## Openings from the piece's middle: [width, from, to] in metres.
const DOORWAY := Vector3(1.0, 0.0, 2.1)
const WINDOW := Vector3(1.0, 1.0, 2.0)
## Foundations reach this far down.
const DEEP_M := 2.0
const SLAB_M := 0.12
const THIN_M := 0.03


## The shapes of `def`: [[Shape3D, Transform3D], ...].
static func of(def: PieceDef) -> Array[Array]:
	var size := def.size_m
	match def.slot:
		&"cell_floor":
			var deep := DEEP_M if def.support_base > 0.0 else size.y
			return [_box(Vector3(size.x, deep, size.z), Vector3(0.0, -deep * 0.5, 0.0))]
		&"edge":
			if def.handed:
				return [_wedge(size)]
			return _wall(size, def.opening)
		&"cell_roof":
			return [_slope(size.x, size.z, size.y, 0.0)]
		&"cell_stairs":
			return [_slope(size.x, size.z, size.y, -Structure.CELL.z * 0.5)]
		&"window":
			return [_box(size, Vector3(0.0, WINDOW.y + size.y * 0.5, 0.0))]
	return [_box(size, Vector3(0.0, size.y * 0.5, 0.0))]


static func _wall(size: Vector3, opening: StringName) -> Array[Array]:
	if opening == &"":
		return [_box(size, Vector3(0.0, size.y * 0.5, 0.0))]
	var hole := DOORWAY if opening == &"door" else WINDOW
	var side := (size.x - hole.x) * 0.5
	var out: Array[Array] = []
	for s: float in [-1.0, 1.0]:
		var middle := Vector3(s * (size.x - side) * 0.5, size.y * 0.5, 0.0)
		out.append(_box(Vector3(side, size.y, size.z), middle))
	var over := size.y - hole.z
	out.append(_box(Vector3(hole.x, over, size.z), Vector3(0.0, size.y - over * 0.5, 0.0)))
	if hole.y > 0.0:
		out.append(_box(Vector3(hole.x, hole.y, size.z), Vector3(0.0, hole.y * 0.5, 0.0)))
	return out


static func _box(size: Vector3, middle: Vector3) -> Array:
	var shape := BoxShape3D.new()
	shape.size = size.max(Vector3.ONE * THIN_M)
	return [shape, Transform3D(Basis.IDENTITY, middle)]


## A slab that rises by `rise` towards -z over `run` metres around z = `mid`.
static func _slope(wide: float, run: float, rise: float, mid: float) -> Array:
	var shape := BoxShape3D.new()
	shape.size = Vector3(wide, SLAB_M, Vector2(run, rise).length())
	var turn := Basis(Vector3.RIGHT, atan2(rise, run))
	var middle := Vector3(0.0, rise * 0.5, mid) - turn.y * SLAB_M * 0.5
	return [shape, Transform3D(turn, middle)]


## Half a wall under a slope, high at +x.
static func _wedge(size: Vector3) -> Array:
	var shape := ConvexPolygonShape3D.new()
	var points := PackedVector3Array()
	for z: float in [-0.5, 0.5]:
		points.append(Vector3(-size.x * 0.5, 0.0, z * size.z))
		points.append(Vector3(size.x * 0.5, 0.0, z * size.z))
		points.append(Vector3(size.x * 0.5, size.y, z * size.z))
	shape.points = points
	return [shape, Transform3D.IDENTITY]
