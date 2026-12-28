class_name RockGaps
extends RefCounted
## Where rocks keep the ground cover away: circles (engine x, engine z, radius)
## per grass cell, given and taken back region by region.

## Cell -> {region: circles}.
var _at := {}
## Region -> the cells its circles reach.
var _cells := {}


## Keeps the plants of `fields` off the rocks of every region `streamer` loads.
static func follow(streamer: Streamer, world: WorldData, fields: Array[GrassField]) -> void:
	var put := func(coord: Vector2i, rocks: Dictionary) -> void:
		var circles := RockSet.circles(world, rocks)
		for f in fields:
			f.set_rocks(coord, circles)
	streamer.region_ready.connect(
		func(r: Region) -> void: put.call(r.coord, r.objects.get("rock", {}))
	)
	streamer.region_gone.connect(func(coord: Vector2i) -> void: put.call(coord, {}))


## Puts `list` in place of what `region` had before, by cells `cell_m` wide.
## Returns the cells that change.
func put(region: Vector2i, list: PackedVector3Array, world: WorldData, cell_m: float) -> Array:
	var touched := {}
	for c: Vector2i in _cells.get(region, []):
		touched[c] = true
		(_at[c] as Dictionary).erase(region)
		if (_at[c] as Dictionary).is_empty():
			_at.erase(c)
	var now := {}
	for h in list:
		var m := world.world_to_grid(Vector3(h.x, 0.0, h.y))
		var lo := Vector2i(floori((m.x - h.z) / cell_m), floori((m.z - h.z) / cell_m))
		var hi := Vector2i(floori((m.x + h.z) / cell_m), floori((m.z + h.z) / cell_m))
		for j in range(lo.y, hi.y + 1):
			for i in range(lo.x, hi.x + 1):
				var c := Vector2i(i, j)
				if not _at.has(c):
					_at[c] = {}
				var there: PackedVector3Array = _at[c].get(region, PackedVector3Array())
				there.append(h)
				_at[c][region] = there
				now[c] = true
				touched[c] = true
	_cells.erase(region)
	if not now.is_empty():
		_cells[region] = now.keys()
	return touched.keys()


## The circles that reach into `cell`, with those of `more`.
func with(cell: Vector2i, more: PackedVector3Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	for list: PackedVector3Array in _at.get(cell, {}).values():
		out.append_array(list)
	out.append_array(more)
	return out
