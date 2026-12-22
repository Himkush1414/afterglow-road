class_name TreeFelling
extends RefCounted
## The state of every tree touched by tools (06 §A5, §A7, §A12; Q-255).
## Chop damage adds up per tree id for the session; at 0 the tree falls,
## toward the player-to-tree direction turned toward the wind. Landing gives
## all its wood; a tree with logs leaves a stump, one without is removed.
## Tapping gives harvest_no_fell, then waits out its cooldown.
## Numbers: the "felling" tuning and the tree defs.

const KEYS: Array[String] = ["fall_wind_deg", "fall_wind_ref_ms"]
## Save values (06 §A12). FALLING: its wood is still to come.
const STANDING := 0
const STUMP := 2
const REMOVED := 3
const FALLING := 4

var errors: PackedStringArray = []

var _cfg := {}
## id -> damage taken while standing (session only).
var _damage := {}
## id -> [state, t_gmin, fall_yaw]
var _trees := {}
## id -> game minute the tree can be tapped again.
var _harvest := {}


## Uses the "felling" tuning `cfg`; false with `errors`.
func setup(cfg: Dictionary) -> bool:
	errors.clear()
	for key in KEYS:
		if not cfg.has(key):
			errors.append("felling: missing %s" % key)
	if errors.is_empty():
		_cfg = cfg
	return errors.is_empty()


## The state of tree `id` (STANDING when untouched).
func state(id: int) -> int:
	return int(_trees[id][0]) if _trees.has(id) else STANDING


## The share of its hit points tree `id` of `def` has left (0..1; 0 once
## felled).
func life(id: int, def: TreeDef) -> float:
	if state(id) != STANDING:
		return 0.0
	return 1.0 - float(_damage.get(id, 0.0)) / maxf(def.hp, 1.0)


## The yaw the tree `id` falls toward (radians; 0 when it never fell).
func fall_yaw(id: int) -> float:
	return float(_trees[id][2]) if _trees.has(id) else 0.0


## One chop of `power` on standing tree `id` of `def`; true when this
## hit fells it (its state is FALLING from then on).
func chop(id: int, def: TreeDef, power: float, yaw: float, now_gmin: float) -> bool:
	if state(id) != STANDING or power <= 0.0:
		return false
	var dmg := float(_damage.get(id, 0.0)) + power
	if dmg < float(def.hp):
		_damage[id] = dmg
		return false
	_damage.erase(id)
	_trees[id] = [FALLING, now_gmin, yaw]
	return true


## The fall yaw (angle of the fall direction as a map (x, z) Vector2) for
## a tree at map `tree` chopped from map `from` (x, z) in
## a wind blowing toward `wind_dir` (x, z) at `wind_ms`.
func fall_direction(from: Vector2, tree: Vector2, wind_dir: Vector2, wind_ms: float) -> float:
	var away := tree - from
	var dir := away.normalized() if away.length() > 1e-6 else Vector2.UP
	var yaw := dir.angle()
	if wind_ms <= 0.0 or wind_dir.length() < 1e-6:
		return yaw
	var turn := deg_to_rad(float(_cfg.fall_wind_deg)) * wind_ms / float(_cfg.fall_wind_ref_ms)
	var gap := angle_difference(yaw, wind_dir.angle())
	return yaw + clampf(gap, -turn, turn)


## The falling tree `id` came to rest: the wood it gives, {"logs", "poles",
## "sticks", "extras"}. {} when it was not falling.
func landed(id: int, def: TreeDef) -> Dictionary:
	if state(id) != FALLING:
		return {}
	_trees[id][0] = STUMP if def.logs > 0 else REMOVED
	return {"logs": def.logs, "poles": def.poles, "sticks": def.sticks, "extras": def.extra_drops}


## Taps standing tree `id` of `def` with a tool of `tool_class` at
## `now_gmin`: {"item", "qty"} of its harvest_no_fell, or {} (no harvest,
## wrong tool, felled, or cooling down).
func tap(id: int, def: TreeDef, tool_class: StringName, now_gmin: float) -> Dictionary:
	if not can_tap(id, def, tool_class, now_gmin):
		return {}
	var h := def.harvest
	_harvest[id] = now_gmin + float(h.cooldown_gday) * GameClock.GMIN_PER_DAY
	return {"item": str(h.item), "qty": int(h.qty)}


## True when tap() would give something now (the prompt is enabled).
func can_tap(id: int, def: TreeDef, tool_class: StringName, now_gmin: float) -> bool:
	var h := def.harvest
	if h.is_empty() or state(id) != STANDING or StringName(str(h.tool)) != tool_class:
		return false
	return now_gmin >= float(_harvest.get(id, -INF))


## The game minute tree `id` can be tapped again (-INF: now).
func tap_ready_gmin(id: int) -> float:
	return float(_harvest.get(id, -INF))


## The trees not standing: id -> [state, t_gmin, fall_yaw].
func down() -> Dictionary:
	return _trees


## {"trees": {id: [state, t_gmin, fall_yaw]}, "tree_harvest":
## {id: ready_gmin}} with ids as strings; the trees `down` still to turn
## into wood are saved as falling.
func to_save(down: Array = []) -> Dictionary:
	var trees := {}
	for id: int in _trees:
		var r: Array = (_trees[id] as Array).duplicate()
		if id in down:
			r[0] = FALLING
		trees[str(id)] = r
	var harvest := {}
	for id: int in _harvest:
		harvest[str(id)] = _harvest[id]
	return {"trees": trees, "tree_harvest": harvest}


## Restores what to_save wrote (unknown states are skipped).
func load_save(d: Dictionary) -> void:
	_trees.clear()
	_harvest.clear()
	_damage.clear()
	var trees: Variant = d.get("trees", {})
	if trees is Dictionary:
		for key: String in trees:
			var r: Variant = trees[key]
			if r is Array and (r as Array).size() == 3 and int(r[0]) in [STUMP, REMOVED, FALLING]:
				_trees[int(key)] = [int(r[0]), float(r[1]), float(r[2])]
	var harvest: Variant = d.get("tree_harvest", {})
	if harvest is Dictionary:
		for key: String in harvest:
			_harvest[int(key)] = float(harvest[key])
