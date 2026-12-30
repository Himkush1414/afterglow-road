class_name BuildSnap
extends RefCounted
## Finds the place in a building a chosen piece would take (16 §2, §3): of
## all places of its kind near the line of sight, the one closest to it that
## is free and held up. A foundation away from every building starts a new
## one. Without a good place the closest one is shown with the reason.

## A foundation this near to a building joins its grid (m).
const JOIN_M := 5.0
## Foundations: the top lies this far above the highest corner, and every
## corner of the ground at most this far below the top (m).
const TOP_M := 0.25
const DEEPEST_M := 1.75
const WATER_M := 0.3
## A place farther than this from the line of sight is not meant (m).
const MISS_M := 1.6
const YAW_STEP := PI / 12.0

const NO_SUPPORT := "ghost.no_support"
## What would hold it was poured and has not set yet.
const WET := "ghost.wet"
const UNEVEN := "ghost.uneven"
const WATER := "ghost.water"
const BLOCKED := "ghost.blocked"
const REACH := "ghost.reach"
const FULL := "ghost.full"


## A place found for a piece.
class Spot:
	## The building, or null: a new one with its grid at `xform`.
	var structure: Structure
	var xform := Transform3D.IDENTITY
	var key := Vector4i.ZERO
	var dir := 0
	## Where the piece would stand in the world.
	var pose := Transform3D.IDENTITY
	var support := 0.0
	## "" when the piece can be put there, else a ui.csv key.
	var reason := ""


## Callable(x, z) -> float: the ground's height.
var height_at := func(_x: float, _z: float) -> float: return 0.0
## Callable(pos) -> float: how deep the water is.
var depth_at := func(_pos: Vector3) -> float: return 0.0
## Callable(def, pose) -> String: a reason of the surroundings (someone or
## something in the way, a forbidden area), "" for none.
var barred := func(_def: PieceDef, _pose: Transform3D) -> String: return ""


## The place for a piece of `def` when one looks from `eye` to `end` (what
## the view ray hits, or its far end; `hit`: it hit something) and pressed
## rotate `turns` times. `have` are the structures' support values. Null:
## nothing here.
func find(
	structures: Array[Structure],
	have: Dictionary,
	def: PieceDef,
	eye: Vector3,
	end: Vector3,
	turns := 0,
	hit := true
) -> Spot:
	var best: Array = []  # [miss in m, structure, key, dir]
	for s in structures:
		best.append_array(_candidates(s, def, eye, end, turns, hit))
	best.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var fallback: Spot = null
	var good: Array[Spot] = []
	var turned: bool = def.slot == &"cell_roof" or def.slot == &"cell_stairs"
	var wanted := 0 if turned else turns
	for c: Array in best:
		var spot := _spot(c[1], c[2], c[3], def, have)
		if spot.reason == "":
			good.append(spot)
			if good.size() > absi(wanted):
				break
		elif fallback == null or (fallback.reason == NO_SUPPORT and spot.reason != NO_SUPPORT):
			fallback = spot
	if not good.is_empty():
		return good[posmod(wanted, good.size())]
	if fallback == null and def.support_base > 0.0 and hit:
		return _new_structure(def, eye, end, turns)
	return fallback


## The free places for `def` in `s` near the line of sight.
func _candidates(
	s: Structure, def: PieceDef, eye: Vector3, end: Vector3, turns: int, hit: bool
) -> Array[Array]:
	var out: Array[Array] = []
	var into := s.xform.affine_inverse()
	var from := into * eye
	var to := into * end
	if not _is_near(s, to):
		return out
	var places: Array = Structure.PLACES.get(def.slot, [])
	var dirs: Array[int] = [0]
	if def.handed:
		dirs = [0, 1]
	if def.slot in [&"cell_roof", &"cell_stairs"]:
		dirs = [_dir_of(to - from, turns)]
	var low := ((from.min(to) - Vector3.ONE * MISS_M) / Structure.CELL).floor()
	var high := ((from.max(to) + Vector3.ONE * MISS_M) / Structure.CELL).floor()
	var top := 0 if def.support_base > 0.0 else int(high.y) + 1
	for i in range(int(low.x), int(high.x) + 1):
		for j in range(int(low.z), int(high.z) + 1):
			for k in range(maxi(int(low.y), 0), top + 1):
				for w: int in places:
					var key := Vector4i(i, j, k, w)
					if not _opens(s, def, key):
						continue
					for dir in dirs:
						var place := Structure.place(key, dir)
						var miss := _miss(place, def.size_m, from, to, hit)
						if miss <= MISS_M and s.refusal(def, key, dir) in ["", "full"]:
							# Of the two ways round, the high end is where one looks.
							if def.handed:
								miss += 0.01 * (place * Vector3(1.0, 0.0, 0.0)).distance_to(to)
							out.append([miss, s, key, dir])
	return out


func _spot(s: Structure, key: Vector4i, dir: int, def: PieceDef, have: Dictionary) -> Spot:
	var spot := Spot.new()
	spot.structure = s
	spot.xform = s.xform
	spot.key = key
	spot.dir = dir
	spot.pose = s.world_place(key, dir)
	spot.support = Support.value_at(s, have.get(s, {}), def, key)
	if s.refusal(def, key, dir) == "full":
		spot.reason = FULL
	elif spot.support <= 0.0:
		spot.reason = WET if Support.waits(s, key) else NO_SUPPORT
	elif def.support_base > 0.0:
		spot.reason = _ground_reason(spot.pose)
	if spot.reason == "":
		spot.reason = barred.call(def, spot.pose)
	return spot


## A foundation in the open: its middle where one looks, turned with the view;
## each turn is a step clockwise, as for a roof.
func _new_structure(def: PieceDef, eye: Vector3, end: Vector3, turns: int) -> Spot:
	var way := end - eye
	var yaw := snappedf(atan2(-way.x, -way.z), YAW_STEP) - turns * YAW_STEP
	var turn := Basis(Vector3.UP, yaw)
	var spot := Spot.new()
	spot.key = Vector4i(0, 0, 0, Structure.Place.TILE)
	spot.support = def.support_base
	var heights := _corner_heights(Transform3D(turn, end))
	var middle := Vector3(end.x, float(heights.max()) + TOP_M, end.z)
	spot.pose = Transform3D(turn, middle)
	spot.xform = Transform3D(turn, middle - turn * Structure.place(spot.key).origin)
	spot.reason = _ground_reason(spot.pose)
	if spot.reason == "":
		spot.reason = barred.call(def, spot.pose)
	return spot


## Whether the ground under a foundation at `pose` will do.
func _ground_reason(pose: Transform3D) -> String:
	for h in _corner_heights(pose):
		if h > pose.origin.y or h < pose.origin.y - DEEPEST_M:
			return UNEVEN
	for c in _corners(pose):
		if float(depth_at.call(Vector3(c.x, height_at.call(c.x, c.z), c.z))) > WATER_M:
			return WATER
	return ""


func _corner_heights(pose: Transform3D) -> Array[float]:
	var out: Array[float] = []
	for c in _corners(pose):
		out.append(float(height_at.call(c.x, c.z)))
	return out


static func _corners(pose: Transform3D) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			out.append(pose * Vector3(x, 0.0, z))
	return out


## Roofs and stairs rise away from the one who looks; each turn is a quarter.
static func _dir_of(way: Vector3, turns: int) -> int:
	return posmod(roundi(atan2(way.x, -way.z) / (PI * 0.5)) + turns, 4)


## How far a piece of `size` at `place` is from what one means: from the
## point one looks at, or with nothing there from the line of sight.
static func _miss(
	place: Transform3D, size: Vector3, from: Vector3, to: Vector3, hit: bool
) -> float:
	var half := Vector3(size.x * 0.5, 0.0, size.z * 0.5)
	if hit:
		var at := place.affine_inverse() * to
		return at.distance_to(at.clamp(-half, half + Vector3(0.0, size.y, 0.0)))
	var middle := place * Vector3(0.0, size.y * 0.5, 0.0)
	return Geometry3D.get_closest_point_to_segment(middle, from, to).distance_to(middle)


## Whether `s` has ground tiles near local point `at`: its grid goes on
## without end, but only the part around the building counts.
static func _is_near(s: Structure, at: Vector3) -> bool:
	var reach := ceili(JOIN_M / Structure.CELL.x)
	var i0 := floori(at.x / Structure.CELL.x)
	var j0 := floori(at.z / Structure.CELL.z)
	for i in range(i0 - reach, i0 + reach + 1):
		for j in range(j0 - reach, j0 + reach + 1):
			var p := s.at(Vector4i(i, j, 0, Structure.Place.TILE))
			if p != null:
				var middle := Structure.place(p.key).origin
				if Vector2(middle.x - at.x, middle.z - at.z).length() <= JOIN_M:
					return true
	return false


## A door or shutter needs a wall with its opening.
static func _opens(s: Structure, def: PieceDef, key: Vector4i) -> bool:
	if key.w != Structure.Place.HANGS_NORTH and key.w != Structure.Place.HANGS_WEST:
		return true
	var side := Structure.Place.NORTH
	if key.w == Structure.Place.HANGS_WEST:
		side = Structure.Place.WEST
	var wall := s.at(Vector4i(key.x, key.y, key.z, side))
	return wall != null and wall.def.opening == def.slot
