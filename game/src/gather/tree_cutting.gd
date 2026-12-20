class_name TreeCutting
extends Node
## Turns chop strikes on trunks into felling (06 §A5.2–3): looks up the
## struck tree, turns the hitter's direction toward the wind at the tree
## for its fall, and applies the chop (TreeFelling). A strike that brings a
## standing tree to 0 removes it from the tree field and is announced with
## `tree_felled`. In its place a FallingTree falls (06 §A5.3); when it comes
## to rest the felling rules learn it and `tree_landed` tells what the
## landing gives. At most `max_awake` fallen trees move at once: the oldest
## is frozen where it is when another falls (06 §A11).

## Tree `tree_id` starts falling toward `yaw` (angle of the map (x, z)
## direction).
signal tree_felled(tree_id: int, yaw: float)
## Tree `tree_id` came to rest; `drops` is what TreeFelling.landed gave
## ({} for a trunk to limb, else {"poles", "sticks"}).
signal tree_landed(tree_id: int, drops: Dictionary)

## Fallen trees still moving, at most this many (06 §A11).
@export var max_awake := 6

var felling := TreeFelling.new()
var errors: PackedStringArray = []

var _field: TreeField
var _trunks: TrunkColliders = null
var _world: WorldData
## engine position -> wind velocity (Vector3, m/s)
var _wind_at: Callable
## -> the game minute now
var _now: Callable
## The tree entries in record model order.
var _entries: Array = []
## model index -> TreeDef
var _defs := {}
var _cfg := {}
## Falling trees still moving, oldest first.
var _awake: Array[FallingTree] = []


## Uses the tree records of `field` in `world` with the tree entries
## `entries` (the order the field was set up with), the wind velocity from
## `wind_at` and the game clock `now`; `cfg` is the "felling" tuning.
func setup(
	field: TreeField,
	world: WorldData,
	entries: Array,
	wind_at: Callable,
	now: Callable,
	cfg: Dictionary
) -> bool:
	_field = field
	_entries = entries
	_defs.clear()
	_world = world
	_wind_at = wind_at
	_now = now
	_cfg = cfg
	var ok := felling.setup(cfg)
	errors = felling.errors
	errors.append_array(FallingTree.missing(cfg))
	return errors.is_empty()


## Listens to the trunk strikes of `trunks`.
func listen(trunks: TrunkColliders) -> void:
	_trunks = trunks
	if not trunks.chopped.is_connected(chop):
		trunks.chopped.connect(chop)


## One chop of `power` on tree `tree_id` by a hitter whose eye is at engine
## position `from`.
func chop(tree_id: int, power: float, from: Vector3) -> void:
	var rec := record_of(tree_id)
	if rec.is_empty():
		return
	var def: TreeDef = rec.def
	var map: Vector2 = rec.map
	var wind: Vector3 = _wind_at.call(_world.map_to_world(Vector3(map.x, 0.0, map.y)))
	var hitter := _world.world_to_map(from)
	var yaw := felling.fall_direction(
		Vector2(hitter.x, hitter.z), map, Vector2(wind.x, wind.z), Vector2(wind.x, wind.z).length()
	)
	if felling.chop(tree_id, def, power, yaw, float(_now.call())):
		var gone := _field.removed
		gone[tree_id] = true
		_field.removed = gone  # no longer drawn
		if _trunks != null:
			_trunks.forget(tree_id)  # nor in the way
		tree_felled.emit(tree_id, yaw)
		_drop(tree_id, rec, yaw)


## Fallen trees still moving (oldest first).
func awake() -> Array[FallingTree]:
	return _awake


## Puts a FallingTree for tree `id` (record `rec`) in its place, falling
## toward `yaw`.
func _drop(id: int, rec: Dictionary, yaw: float) -> void:
	var map: Vector2 = rec.map
	var base := _world.map_to_world(Vector3(map.x, 0.0, map.y))
	base.y = _world.height_at(base.x, base.z)
	var body := FallingTree.new()
	body.setup(id, rec.def, base, rec.yaw, rec.scale, yaw, _mesh_of(id, rec.model), _cfg)
	body.landed.connect(_on_landed.bind(rec.def), CONNECT_ONE_SHOT)
	_awake.append(body)
	add_child(body)
	while _awake.size() > maxi(max_awake, 0):
		_awake[0].settle()  # landed takes it off the list


## The near-tier mesh tree `id` of type `model` is drawn with (null: none).
func _mesh_of(id: int, model: int) -> Mesh:
	var meshes := _field.variant_meshes(model)
	if meshes.is_empty():
		return null
	var ci := id >> TreeField.RECORD_BITS
	var i := id & ((1 << TreeField.RECORD_BITS) - 1)
	return meshes[TreeField.record_hash(ci, i) % meshes.size()]


func _on_landed(tree_id: int, _xform: Transform3D, def: TreeDef) -> void:
	for k in range(_awake.size() - 1, -1, -1):
		if _awake[k].tree_id == tree_id:
			_awake.remove_at(k)
	tree_landed.emit(tree_id, felling.landed(tree_id, def))


## The record of tree `id` (chunk index << RECORD_BITS | record): the
## field's decoded fields plus "def" (its TreeDef); {} when there is no
## such tree.
func record_of(id: int) -> Dictionary:
	var ci := id >> TreeField.RECORD_BITS
	var n := WorldData.TREE_CHUNKS_PER_SIDE
	if id < 0 or ci >= n * n:
		return {}
	var chunk := Vector2i(ci % n, ci / n)
	var i := id & ((1 << TreeField.RECORD_BITS) - 1)
	var raw := _field.chunk_records(chunk)
	if (i + 1) * TreeField.RECORD_BYTES > raw.size():
		return {}
	var r := TreeField.decode(raw, chunk, i)
	var model: int = r.model
	if model >= _entries.size():
		return {}
	if not _defs.has(model):
		_defs[model] = TreeDef.from_dict(_entries[model])
	r["def"] = _defs[model]
	return r
