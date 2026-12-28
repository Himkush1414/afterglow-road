class_name Streamer
extends Node3D
## Region lifecycle (03 §10, 05 §8): a region is loaded while a tracked body
## is within LOAD_M of its box and unloaded once every tracked body is beyond
## UNLOAD_M; states UNLOADED -> LOADING -> ACTIVE -> UNLOADING -> UNLOADED.
## Load steps are spread over frames within the preset's time budget. Saved
## deltas come from the active save slot; deltas of unloaded regions are kept
## until the next save.

## A region is loaded with all its things, or is about to be freed.
signal region_ready(region: Region)
signal region_gone(coord: Vector2i)

const LOAD_M := 384.0
const UNLOAD_M := 448.0
## Budget per frame when no quality preset is applied, milliseconds.
const DEFAULT_BUDGET_MS := 2.0

var budget_ms := DEFAULT_BUDGET_MS
## Applied to loose-item entries on region load and save (the Game sets
## ItemRules with its clock); identity by default.
var item_filter: Callable = func(entries: Array) -> Array: return entries

var _world: WorldData
var _per_side := 0
var _bodies: Array[Node3D] = []
## Vector2i -> Region (loading or active)
var _regions := {}
## Vector2i regions waiting to load, in request order.
var _queue: Array[Vector2i] = []
## Vector2i -> delta of regions unloaded since the last save
var _kept := {}


func setup(world: WorldData) -> void:
	for r: Vector2i in _regions.keys():
		_unload(r)
	_world = world
	_per_side = world.regions_per_side
	var budget: Variant = Quality.value("region_budget_ms")
	budget_ms = float(budget) if budget != null else DEFAULT_BUDGET_MS


func track(body: Node3D) -> void:
	if not _bodies.has(body):
		_bodies.append(body)


func untrack(body: Node3D) -> void:
	_bodies.erase(body)


func state_of(region: Vector2i) -> Region.State:
	return (_regions[region] as Region).state if _regions.has(region) else Region.State.UNLOADED


func region_node(region: Vector2i) -> Region:
	return _regions.get(region)


func loaded_regions() -> Array:
	return _regions.keys()


## Deltas to save: every loaded region's plus those kept from unloaded ones,
## leaving out empty ones (SaveGame.region_source).
func deltas() -> Dictionary:
	var out := _kept.duplicate(true)
	for r: Vector2i in _regions:
		var d := (_regions[r] as Region).delta()
		if not d.is_empty():
			out[r] = d
	return out


## Puts a new loose item into the region at its position: a loaded region
## takes the node; otherwise it joins that region's kept change set and the
## node is freed.
func place_item(w: WorldItem, at: Transform3D) -> void:
	var r := _world.region_of(at.origin)
	var region: Region = _regions.get(r)
	if region != null:
		w.transform = at
		region.add_item(w)
		return
	var d: Dictionary = _kept.get(r, {})
	var entries: Array = d.get("items", [])
	entries.append(_entry_of(w, at))
	d["items"] = entries
	_kept[r] = d
	w.free()


## Adds a scorch mark at engine position `at` (radius `r` metres) to the
## region there: a loaded region takes it; otherwise it joins that
## region's kept change set (map coordinates).
func add_scorch(at: Vector3, r: float) -> void:
	var rg := _world.region_of(at)
	var region: Region = _regions.get(rg)
	if region != null:
		region.add_scorch(at, r)
		return
	var d: Dictionary = _kept.get(rg, {})
	var marks: Array = d.get("burnt", [])
	marks.append({"pos": _world.world_to_map(at), "r": r})
	d["burnt"] = marks
	_kept[rg] = d


func _entry_of(w: WorldItem, at: Transform3D) -> Dictionary:
	var xf := at
	xf.origin = _world.world_to_map(at.origin)
	return {
		"uid": w.uid,
		"stack": w.stack.to_save(),
		"xform": xf,
		"dropped_gmin": w.dropped_gmin,
		"by_player": w.by_player,
	}


## Distance in the map plane from grid point `m` to the box of `region`.
func distance_to_region(m: Vector2, region: Vector2i) -> float:
	var lo := Vector2(region) * WorldData.REGION_M
	var hi := lo + Vector2(WorldData.REGION_M, WorldData.REGION_M)
	return m.distance_to(m.clamp(lo, hi))


func _process(_delta: float) -> void:
	if _world != null:
		update()


## One streaming tick: decide loads and unloads, then run load steps until
## the budget is used (at least one step).
func update() -> void:
	var points: Array[Vector2] = []
	for b in _bodies:
		if is_instance_valid(b):
			var m := _world.world_to_grid(b.global_position)
			points.append(Vector2(m.x, m.z))
	for p in points:
		var lo := Vector2i(((p - Vector2.ONE * LOAD_M) / WorldData.REGION_M).floor()).max(
			Vector2i.ZERO
		)
		var hi := Vector2i(((p + Vector2.ONE * LOAD_M) / WorldData.REGION_M).floor()).min(
			Vector2i.ONE * (_per_side - 1)
		)
		for rz in range(lo.y, hi.y + 1):
			for rx in range(lo.x, hi.x + 1):
				var r := Vector2i(rx, rz)
				if not _regions.has(r) and distance_to_region(p, r) <= LOAD_M:
					_request(r)
	for r: Vector2i in _regions.keys():
		var near := INF
		for p in points:
			near = minf(near, distance_to_region(p, r))
		if near > UNLOAD_M:
			_unload(r)
	var start := Time.get_ticks_usec()
	while not _queue.is_empty():
		var region: Region = _regions[_queue[0]]
		if region.load_step():
			_queue.pop_front()
			region_ready.emit(region)
		if (Time.get_ticks_usec() - start) / 1000.0 >= budget_ms:
			break


func _request(r: Vector2i) -> void:
	var region := Region.new(r)
	region.item_filter = item_filter
	add_child(region)
	var delta: Dictionary = _kept.get(r, {})
	_kept.erase(r)
	if delta.is_empty() and SaveGame.active_slot != "":
		delta = SaveGame.load_region(SaveGame.active_slot, r)
	region.begin_load(delta, _world, RockKit.shared())
	_regions[r] = region
	_queue.append(r)


func _unload(r: Vector2i) -> void:
	var region: Region = _regions[r]
	region.state = Region.State.UNLOADING
	var d := region.delta()
	if not d.is_empty():
		_kept[r] = d
	_queue.erase(r)
	_regions.erase(r)
	region.state = Region.State.UNLOADED
	region_gone.emit(r)
	region.queue_free()
