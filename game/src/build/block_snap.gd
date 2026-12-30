class_name BlockSnap
extends RefCounted
## Finds where a block goes (CampBlock): against the side of a block one looks
## at, on its grid, or on the ground and floors, turned with the view. A block
## needs something under it; without that, or with something in the way, the
## place is shown with the reason.

const GRID_M := 0.5
const GRID_UP_M := 0.25
## On the ground this near to a block the next one joins its grid (m).
const JOIN_M := 1.25
## A block may touch its surroundings this much (m).
const SLACK_M := 0.05
## The ground may be this far under a block, or reach this far up its side.
const GAP_M := 0.12
const SUNK_M := 0.6
## So much of a block in a row must look out of the ground (m).
const PEEP_M := 0.1
## Of the nine places looked at under a block so many must be held.
const LEAST_HELD := 1
const YAW_STEP := PI / 12.0
const WATER_M := 0.3
## Whether what is under it may be this steep.
const FLAT := 0.7

const NOTHING_UNDER := "ghost.nothing_under"

## Callable(x, z) -> float: the ground's height.
var height_at := func(_x: float, _z: float) -> float: return -INF
## Callable(pos) -> float: how deep the water is.
var depth_at := func(_pos: Vector3) -> float: return 0.0
var space: PhysicsDirectSpaceState3D
## The one who builds: never looked at, but must not be walled in.
var exclude: Array[RID] = []


## [place, reason] for a block of `def` when one looks from `eye` to `end`
## (what the view meets, if `hit`) and turned it `turns` times; [] in the air.
func find(eye: Vector3, end: Vector3, hit: bool, turns: int, def: PieceDef) -> Array:
	if not hit:
		return []
	var way := (end - eye).normalized()
	var ray := PhysicsRayQueryParameters3D.create(eye, end + way * 0.1)
	ray.exclude = exclude
	var seen := space.intersect_ray(ray)
	if seen.is_empty():
		return []
	var on := seen.collider as CampBlock
	if on != null:
		var at := beside(on, seen.position, seen.normal, def.size_m, turns)
		return [at, reason_at(at, def.size_m)]
	var near := _neighbour(seen.position)
	if near != null:
		var row := in_row(near, seen.position, def.size_m, turns)
		return [row, reason_at(row, def.size_m)]
	var yaw := snappedf(atan2(-way.x, -way.z), YAW_STEP) - turns * YAW_STEP
	var pose := Transform3D(Basis(Vector3.UP, yaw), seen.position)
	if (seen.normal as Vector3).y < FLAT:
		return [pose, "ghost.steep"]
	pose.origin.y = _bed(pose, def.size_m)
	return [pose, reason_at(pose, def.size_m)]


## The place next to block `on` for one of `size_m`, where one looks at `point`
## of its face with `normal`: on the grid of `on`, a quarter round per turn.
static func beside(
	on: CampBlock, point: Vector3, normal: Vector3, size_m: Vector3, turns: int
) -> Transform3D:
	var into := on.global_transform.affine_inverse()
	var p := into * point
	var n := into.basis * normal
	var axis := n.abs().max_axis_index()
	var quarter := posmod(turns, 4)
	var mine := size_m
	if quarter % 2 == 1:
		mine = Vector3(size_m.z, size_m.y, size_m.x)
	var middle := p - Vector3(0.0, mine.y * 0.5, 0.0)
	middle[axis] += signf(n[axis]) * mine[axis] * 0.5
	middle.y = snappedf(middle.y, GRID_UP_M)
	return _on_grid(on, middle, mine, quarter)


## The place on the grid of block `on` for one of `size_m` where one looks at
## the ground at `point`: level with `on` while it still shows over the ground
## and has no gap under it, else a step up or down.
static func in_row(on: CampBlock, point: Vector3, size_m: Vector3, turns: int) -> Transform3D:
	var middle := on.global_transform.affine_inverse() * point
	if middle.y > -GAP_M and middle.y < size_m.y - PEEP_M:
		middle.y = 0.0
	else:
		middle.y = floorf((middle.y + GAP_M) / GRID_UP_M) * GRID_UP_M
	var quarter := posmod(turns, 4)
	var mine := size_m
	if quarter % 2 == 1:
		mine = Vector3(size_m.z, size_m.y, size_m.x)
	return _on_grid(on, middle, mine, quarter)


## The place nearest to `middle` where the edges of a block as wide as `mine`
## lie on the grid of `on`, in the space of `on`.
static func _on_grid(on: CampBlock, middle: Vector3, mine: Vector3, quarter: int) -> Transform3D:
	var at := middle
	for i: int in [0, 2]:
		var low := on.size[i] * -0.5
		at[i] = snappedf(middle[i] - mine[i] * 0.5 - low, GRID_M) + low + mine[i] * 0.5
	return on.global_transform * Transform3D(Basis(Vector3.UP, -quarter * PI * 0.5), at)


## The nearest block to `point` within JOIN_M, or null.
func _neighbour(point: Vector3) -> CampBlock:
	var ball := SphereShape3D.new()
	ball.radius = JOIN_M
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = ball
	q.transform.origin = point
	q.collision_mask = Camp.PIECE
	var best: CampBlock = null
	for found in space.intersect_shape(q, 32):
		var b := found.collider as CampBlock
		if b != null and (best == null or _apart(b, point) < _apart(best, point)):
			best = b
	return best


static func _apart(b: CampBlock, point: Vector3) -> float:
	return b.global_position.distance_squared_to(point)


## How high the underside of a block at `pose` lies on the ground: where it is
## lowest, so that no gap shows, or as high as what else is under its middle.
func _bed(pose: Transform3D, size_m: Vector3) -> float:
	var y := pose.origin.y
	if y - float(height_at.call(pose.origin.x, pose.origin.z)) > GAP_M:
		return y
	for x: float in [-0.5, 0.5]:
		for z: float in [-0.5, 0.5]:
			var c := pose * Vector3(size_m.x * x, 0.0, size_m.z * z)
			y = minf(y, float(height_at.call(c.x, c.z)))
	return maxf(y, pose.origin.y - size_m.y * 0.5)


## Why a block of `size_m` cannot stand at `pose`, "" when it can.
func reason_at(pose: Transform3D, size_m: Vector3) -> String:
	if float(depth_at.call(pose.origin)) > WATER_M:
		return "ghost.water"
	var box := BoxShape3D.new()
	box.size = size_m - Vector3.ONE * SLACK_M
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = box
	q.transform = pose.translated_local(Vector3.UP * size_m.y * 0.5)
	q.collision_mask = Builder.IN_THE_WAY
	for found in space.intersect_shape(q, 4):
		var layer := (found.collider as CollisionObject3D).collision_layer
		if layer & Builder.PLAYER != 0:
			return "ghost.occupied"
		return "ghost.tree" if layer & Builder.TREES != 0 else "ghost.blocked"
	return "" if held(pose, size_m) >= LEAST_HELD else NOTHING_UNDER


## At how many of nine places something is right under a block at `pose`.
func held(pose: Transform3D, size_m: Vector3) -> int:
	var n := 0
	for x: float in [-0.4, 0.0, 0.4]:
		for z: float in [-0.4, 0.0, 0.4]:
			var at := pose * Vector3(size_m.x * x, 0.0, size_m.z * z)
			var gap := at.y - float(height_at.call(at.x, at.z))
			if gap < GAP_M and gap > -SUNK_M:
				n += 1
				continue
			var up := pose.basis.y
			var ray := PhysicsRayQueryParameters3D.create(
				at + up * 0.03, at - up * GAP_M, Camp.SOLID | Camp.PIECE
			)
			ray.exclude = exclude
			n += int(not space.intersect_ray(ray).is_empty())
	return n
