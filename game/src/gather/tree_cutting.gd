class_name TreeCutting
extends Node
## Turns chop strikes on trunks into felling (06 §A5.2–3): looks up the
## struck tree, turns the hitter's direction toward the wind at the tree
## for its fall, shakes the tree (TreeShake) and applies the chop
## (TreeFelling). A strike that brings a
## standing tree to 0 removes it from the tree field and is announced with
## `tree_felled`. In its place a FallingTree falls (06 §A5.3); when it comes
## to rest the felling rules learn it and `tree_landed` tells what the
## landing gives. At most `max_awake` fallen trees move at once: the oldest
## is laid down at once when another falls (06 §A11). A fallen tree is no
## chop target. young_drop_s after landing all of it turns into its wood:
## loose items lying on the ground, placed by `place_item` (06 §A5.4); a tree
## with logs leaves a stump.

## Tree `tree_id` starts falling toward `yaw` (angle of the map (x, z)
## direction).
signal tree_felled(tree_id: int, yaw: float)
## Tree `tree_id` came to rest and will turn into `drops` ({"logs", "poles",
## "sticks", "extras"}).
signal tree_landed(tree_id: int, drops: Dictionary)
## Standing tree `tree_id` was tapped and gave `qty` of item `item` (06 §A5.6).
signal tree_tapped(tree_id: int, item: StringName, qty: int)

## The "felling" tuning keys for the drops.
const DROP_KEYS: Array[String] = ["young_drop_s", "pole_item", "stick_item", "log_item"]
## A piece is laid with its middle this far above the ground, metres.
const LAY_M := 0.08
## The crown starts at this share of the trunk; its sticks lie from there to
## the top, up to CROWN_WIDTH of the crown radius to either side.
const CROWN_FROM := 0.35
const CROWN_WIDTH := 0.6
## A stick lies turned from the trunk's line by up to this (radians), as a
## branch does.
const STICK_TURN := 1.2
## The same for a log, and how far beside the trunk's line it lies (m).
const LOG_TURN := 0.5
const LOG_ASIDE_M := 0.3

## Fallen trees still moving, at most this many (06 §A11).
@export var max_awake := 6

var felling := TreeFelling.new()
var errors: PackedStringArray = []
## Places a new loose item (WorldItem, transform) in the world; the Game
## routes it into its region, by default it joins this node.
var place_item: Callable = func(w: WorldItem, at: Transform3D) -> void:
	add_child(w)
	w.global_transform = at
## Draws the stumps of felled trees (null: none).
var stumps: Stumps = null
## Shakes the struck tree (06 §A5.2).
var shake := TreeShake.new()
## item id -> ItemDef (null when unknown)
var item_of: Callable = func(id: StringName) -> ItemDef: return ContentDB.item(id)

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
## Item ids already reported missing.
var _missing := {}
## tree id -> its record, kept from the fall to the stump (the field marks
## a felled record removed, so record_of no longer finds it).
var _fallen := {}


func _init() -> void:
	shake.name = "TreeShake"
	add_child(shake)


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
	shake.setup(cfg.get("shake", {}))
	var ok := felling.setup(cfg)
	errors = felling.errors
	errors.append_array(FallingTree.missing(cfg))
	for key in DROP_KEYS:
		if not cfg.has(key):
			errors.append("felling: missing %s" % key)
	return errors.is_empty()


## Listens to the trunk strikes of `trunks`.
func listen(trunks: TrunkColliders) -> void:
	_trunks = trunks
	trunks.about_tree = about
	if not trunks.chopped.is_connected(chop):
		trunks.chopped.connect(chop)


## What tree `tree_id` is and its life left (ToolTarget.about).
func about(tree_id: int) -> Dictionary:
	var rec := record_of(tree_id)
	if rec.is_empty():
		return {}
	return {"name_key": (rec.def as TreeDef).name_key, "left": felling.life(tree_id, rec.def)}


## One chop of `power` on tree `tree_id` by a hitter whose eye is at engine
## position `from`.
func chop(tree_id: int, power: float, from: Vector3) -> void:
	var rec := record_of(tree_id)
	if rec.is_empty():
		return
	var def: TreeDef = rec.def
	var map: Vector2 = rec.map
	var wind: Vector3 = _wind_at.call(_world.grid_to_world(Vector3(map.x, 0.0, map.y)))
	var hitter := _world.world_to_grid(from)
	var yaw := felling.fall_direction(
		Vector2(hitter.x, hitter.z), map, Vector2(wind.x, wind.z), Vector2(wind.x, wind.z).length()
	)
	if felling.state(tree_id) == TreeFelling.STANDING and power > 0.0:
		var foot := _world.grid_to_world(Vector3(map.x, 0.0, map.y))
		var away := Vector2(foot.x - from.x, foot.z - from.z)
		shake.strike(foot, away, def.trunk_r_m * float(rec.scale))
	if felling.chop(tree_id, def, power, yaw, float(_now.call())):
		var gone := _field.removed
		gone[tree_id] = true
		_field.removed = gone  # no longer drawn
		if _trunks != null:
			_trunks.forget(tree_id)  # nor in the way
		tree_felled.emit(tree_id, yaw)
		_drop(tree_id, rec, yaw)


## The state of every tree not standing (TreeFelling.to_save).
func to_save() -> Dictionary:
	var out := felling.to_save(_fallen.keys())
	out["of"] = WorldMatch.id(_world, WorldMatch.TREES)
	return out


## Takes the trees out of the world that `data` (to_save) has as felled and
## draws their stumps. A tree saved before it turned into its wood falls
## once more, so no wood is lost. Tree ids only mean something in the world
## they were saved in: in another one all trees stand.
func load_save(data: Variant) -> bool:
	if not data is Dictionary:
		return false
	if str((data as Dictionary).get("of", "")) != WorldMatch.id(_world, WorldMatch.TREES):
		Log.info("trees", "the save is from another world: its felled trees stand again")
		return true
	felling.load_save(data)
	var gone := _field.removed
	for id: int in felling.down():
		var rec := record_of(id)
		if rec.is_empty():
			continue
		gone[id] = true
		if felling.state(id) == TreeFelling.FALLING:
			_drop(id, rec, felling.fall_yaw(id))
		elif felling.state(id) == TreeFelling.STUMP:
			_fallen[id] = rec
			_add_stump(id, rec.def)
	_field.removed = gone
	return true


## Fallen trees still moving (oldest first).
func awake() -> Array[FallingTree]:
	return _awake


## Puts a FallingTree for tree `id` (record `rec`) in its place, falling
## toward `yaw`.
func _drop(id: int, rec: Dictionary, yaw: float) -> void:
	var map: Vector2 = rec.map
	var base := _world.grid_to_world(Vector3(map.x, 0.0, map.y))
	base.y = TrunkColliders.foot_y(_world, base, float(rec.def.trunk_r_m) * float(rec.scale))
	_fallen[id] = rec
	var body := FallingTree.new()
	body.setup(id, rec.def, base, rec.yaw, rec.scale, yaw, _mesh_of(id, rec.model), _cfg)
	body.landed.connect(_on_landed.bind(rec.def, body), CONNECT_ONE_SHOT)
	_awake.append(body)
	add_child(body)
	while _awake.size() > maxi(max_awake, 0):
		_awake[0].settle()  # landed takes it off the list


## The near-tier (T0) mesh tree `id` of type `model` falls with (null:
## none): the player watches the fall from close by.
func _mesh_of(id: int, model: int) -> Mesh:
	var meshes := _field.variant_meshes(model, TreeField.T0)
	if meshes.is_empty():
		return null
	var ci := id >> TreeField.RECORD_BITS
	var i := id & ((1 << TreeField.RECORD_BITS) - 1)
	return meshes[TreeField.record_hash(ci, i) % meshes.size()]


func _on_landed(tree_id: int, _xform: Transform3D, def: TreeDef, body: FallingTree) -> void:
	for k in range(_awake.size() - 1, -1, -1):
		if _awake[k].tree_id == tree_id:
			_awake.remove_at(k)
	var drops := felling.landed(tree_id, def)
	tree_landed.emit(tree_id, drops)
	if drops.is_empty():
		return
	var wait := get_tree().create_timer(float(_cfg.young_drop_s), false, true)
	wait.timeout.connect(_break_up.bind(body, def, drops))


## The item ids the extra drops `extras` ({"item", "qty", "chance",
## "condition"}) of tree `id` give, each rolled against its chance with the
## save's stream for the tree; drops with a condition are not given (none
## are defined).
func extras_of(id: int, extras: Array) -> Array[StringName]:
	var out: Array[StringName] = []
	var rng := Rng.for_save_key(id)
	for e: Dictionary in extras:
		if str(e.get("condition", "")) != "":
			continue
		if rng.randf() < float(e.get("chance", 1.0)):
			for _k in int(e.get("qty", 1)):
				out.append(StringName(str(e.item)))
	return out


## Draws the stump of tree `id` of `def` (when there is a stump renderer).
func _add_stump(id: int, def: TreeDef) -> void:
	var rec: Dictionary = _fallen.get(id, {})
	_fallen.erase(id)
	if stumps != null and not rec.is_empty():
		stumps.add(id, rec.map, rec.yaw, def.trunk_r_m * float(rec.scale), def.species)


## A loose item `id` placed at `at` (engine) turned by `turn`; a missing item
## is reported once and skipped.
func _spawn(id: StringName, at: Vector3, turn := Basis()) -> void:
	var def: ItemDef = item_of.call(id)
	if def == null:
		if not _missing.has(id):
			_missing[id] = true
			Log.warn("trees", "no item '%s' for a fallen tree" % id)
		return
	var now := float(_now.call())
	var w := WorldItem.new()
	w.setup(ItemStack.of(def, 1, now))
	w.dropped_gmin = now
	place_item.call(w, Transform3D(turn, at))


## The fallen `body` turns into its wood `drops` (TreeFelling.landed), all of
## it lying on the ground: logs, poles and extras along the trunk, the sticks
## around the crown. A tree with logs leaves its stump.
func _break_up(body: FallingTree, def: TreeDef, drops: Dictionary) -> void:
	if not is_instance_valid(body) or body.is_queued_for_deletion():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = body.tree_id
	var trunk: Array[StringName] = []
	for _k in int(drops.logs):
		trunk.append(StringName(str(_cfg.log_item)))
	for _k in int(drops.poles):
		trunk.append(StringName(str(_cfg.pole_item)))
	trunk.append_array(extras_of(body.tree_id, drops.extras))
	for k in trunk.size():
		var along := body.trunk_m * (k + 0.5) / trunk.size()
		var turn := rng.randf_range(-1.0, 1.0) * LOG_TURN
		_lay(body, trunk[k], along, rng.randf_range(-1.0, 1.0) * LOG_ASIDE_M, turn)
	var wide := def.canopy_r_m * body.length_m / def.height_m * CROWN_WIDTH
	var sticks := int(drops.sticks)
	for k in sticks:
		var u := (k + rng.randf_range(0.2, 0.8)) / sticks
		var along := body.length_m * lerpf(CROWN_FROM, 1.0, u)
		var side := 1.0 if k % 2 == 0 else -1.0
		var out := side * rng.randf_range(0.2, 1.0) * wide
		var turn := side * rng.randf_range(0.2, 1.0) * STICK_TURN
		_lay(body, StringName(str(_cfg.stick_item)), along, out, turn)
	if felling.state(body.tree_id) == TreeFelling.STUMP:
		_add_stump(body.tree_id, def)
	_fallen.erase(body.tree_id)
	body.queue_free()


## Lays item `id` on the ground beside the fallen `body`: `along` its trunk
## from the cut, `out` metres to the side, turned by `turn` radians from the
## trunk's line.
func _lay(body: FallingTree, id: StringName, along: float, out: float, turn: float) -> void:
	var line := body.global_basis.y
	var flat := Vector3(line.x, 0.0, line.z).normalized()
	var at := body.global_position + line * along + flat.cross(Vector3.UP) * out
	var dir := flat.rotated(Vector3.UP, -turn)
	var lying := Basis(Vector3.UP.cross(dir), Vector3.UP, dir)
	_spawn(id, body.ground_under(at) + Vector3.UP * LAY_M, lying * Basis(Vector3.RIGHT, PI / 2.0))


## Taps standing tree `id` with a tool of `tool_class` now: {"item", "qty"}
## of its harvest, announced with tree_tapped, or {} (nothing to give).
func tap(id: int, tool_class: StringName) -> Dictionary:
	var rec := record_of(id)
	if rec.is_empty():
		return {}
	var got := felling.tap(id, rec.def, tool_class, float(_now.call()))
	if not got.is_empty():
		tree_tapped.emit(id, StringName(got.item), int(got.qty))
	return got


## True when tapping tree `id` with `tool_class` would give something now.
func can_tap(id: int, tool_class: StringName) -> bool:
	var rec := record_of(id)
	return not rec.is_empty() and felling.can_tap(id, rec.def, tool_class, float(_now.call()))


## The record of tree `id` (chunk index << RECORD_BITS | record): the
## field's decoded fields plus "def" (its TreeDef); {} when there is no
## such tree.
func record_of(id: int) -> Dictionary:
	var ci := id >> TreeField.RECORD_BITS
	var n := _world.tree_chunks_per_side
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
