class_name WaterLevels
extends RefCounted
## A map of the water level around lakes and rivers, for the ground shader:
## the ground knows from it how high it lies above the water beside it. One
## RG8 height code (as height.bin) per cell of CELL_M; 0 = no water near.

const CELL_M := 4.0
## How far the level is written beyond the edge of the water, metres.
const REACH_M := 12.0


## The map of a world with `side` cells a side. `lakes` and `rivers` as
## Water keeps them (map coordinates), `bank_m` how far a river is drawn
## beyond its width, `code_of(level)` the height code of a level.
static func bake(
	side: int, lakes: Array[Dictionary], rivers: Array[Dictionary], bank_m: float, code_of: Callable
) -> Image:
	var data := PackedByteArray()
	data.resize(side * side * 2)
	for r in rivers:
		_river(data, side, r, bank_m + REACH_M, code_of)
	for lake in lakes:
		for grown: PackedVector2Array in Geometry2D.offset_polygon(lake.polygon, REACH_M):
			_fill(data, side, grown, maxi(int(code_of.call(lake.level)), 1))
	return Image.create_from_data(side, side, false, Image.FORMAT_RG8, data)


## Writes `code` into every cell whose centre lies between the outermost
## edges of `polygon` in its row (exact for a lake without bays).
static func _fill(data: PackedByteArray, side: int, polygon: PackedVector2Array, code: int) -> void:
	var box := Rect2(polygon[0], Vector2.ZERO)
	for p in polygon:
		box = box.expand(p)
	var last := mini(floori(box.end.y / CELL_M), side - 1)
	for j in range(maxi(floori(box.position.y / CELL_M), 0), last + 1):
		var z := (j + 0.5) * CELL_M
		var lo := INF
		var hi := -INF
		for i in polygon.size():
			var a := polygon[i]
			var b := polygon[(i + 1) % polygon.size()]
			if (a.y > z) != (b.y > z):
				var x := lerpf(a.x, b.x, (z - a.y) / (b.y - a.y))
				lo = minf(lo, x)
				hi = maxf(hi, x)
		if lo > hi:
			continue
		var i0 := maxi(ceili(lo / CELL_M - 0.5), 0)
		var i1 := mini(floori(hi / CELL_M - 0.5), side - 1)
		for i in range(i0, i1 + 1):
			data.encode_u16((j * side + i) * 2, code)


## Writes a river's level: each cell takes it from the nearest point of the
## centre line.
static func _river(
	data: PackedByteArray, side: int, r: Dictionary, beyond_m: float, code_of: Callable
) -> void:
	var centre: PackedVector2Array = r.centre
	var level: PackedFloat32Array = r.level
	var width: PackedFloat32Array = r.width
	var nearest := {}  # cell index -> squared distance to the line
	for k in centre.size() - 1:
		var a := centre[k]
		var ab := centre[k + 1] - a
		var long := maxf(ab.length_squared(), 1e-9)
		var half := maxf(width[k], width[k + 1]) * 0.5 + beyond_m
		var lo := a.min(centre[k + 1]) - Vector2(half, half)
		var hi := a.max(centre[k + 1]) + Vector2(half, half)
		for j in range(maxi(floori(lo.y / CELL_M), 0), mini(floori(hi.y / CELL_M), side - 1) + 1):
			for i in range(
				maxi(floori(lo.x / CELL_M), 0), mini(floori(hi.x / CELL_M), side - 1) + 1
			):
				var p := Vector2(i + 0.5, j + 0.5) * CELL_M
				var t := clampf((p - a).dot(ab) / long, 0.0, 1.0)
				var d := p.distance_squared_to(a + ab * t)
				var at := j * side + i
				if d > half * half or d >= float(nearest.get(at, INF)):
					continue
				nearest[at] = d
				var code := int(code_of.call(lerpf(level[k], level[k + 1], t)))
				data.encode_u16(at * 2, maxi(code, 1))
