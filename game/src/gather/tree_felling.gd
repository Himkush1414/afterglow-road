class_name TreeFelling
extends RefCounted
## The state of every tree touched by tools (06 §A5, §A7, §A12; Q-255).
## Chop damage adds up per tree id for the session; at 0 the tree falls,
## toward the player-to-tree direction turned toward the wind. Landing gives
## its poles and sticks. A tree with logs then is a felled trunk whose
## limbing gives one log (the extras with the first) every
## limb_hits_per_log hits, then a stump; one without logs is removed.
## Tapping gives harvest_no_fell, then waits out its cooldown.
## Numbers: the "felling" tuning and the tree defs.

const KEYS: Array[String] = ["limb_hits_per_log", "fall_wind_deg", "fall_wind_ref_ms"]
## Save values (06 §A12); FALLING is not saved (it loads as FELLED).
const STANDING := 0
const FELLED := 1
const STUMP := 2
const REMOVED := 3
const FALLING := 4

var errors: PackedStringArray = []

var _cfg := {}
## id -> damage taken while standing (session only).
var _damage := {}
## id -> [state, t_gmin, fall_yaw, logs_left]
var _trees := {}
## id -> limbing hits toward the next log (session only).
var _limb := {}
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


## Logs left on the felled trunk of `id` (0 otherwise).
func logs_left(id: int) -> int:
	return int(_trees[id][3]) if state(id) == FELLED else 0


## The share of its life tree `id` of `def` has left: of its hit points while
## it stands, of the hits its lying trunk takes once felled (0..1).
func life(id: int, def: TreeDef) -> float:
	if state(id) == STANDING:
		return 1.0 - float(_damage.get(id, 0.0)) / maxf(def.hp, 1.0)
	var all := maxi(def.logs, 1) * int(_cfg.limb_hits_per_log)
	return (logs_left(id) * int(_cfg.limb_hits_per_log) - int(_limb.get(id, 0))) / float(all)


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
	_trees[id] = [FALLING, now_gmin, yaw, def.logs]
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


## The falling tree `id` came to rest: what its crown gives, {"poles",
## "sticks"}; its trunk is left to limb when it has logs. {} when it was not
## falling.
func landed(id: int, def: TreeDef) -> Dictionary:
	if state(id) != FALLING:
		return {}
	_trees[id][0] = FELLED if def.logs > 0 else REMOVED
	return {"poles": def.poles, "sticks": def.sticks}


## One limbing hit on the felled trunk `id`: every limb_hits_per_log hits
## gives {"logs": 1, "extras": def.extra_drops on the first log, else []};
## after the last log the trunk is a stump. {} for a hit that gives nothing
## yet.
func limb(id: int, def: TreeDef) -> Dictionary:
	if state(id) != FELLED:
		return {}
	var hits := int(_limb.get(id, 0)) + 1
	if hits < int(_cfg.limb_hits_per_log):
		_limb[id] = hits
		return {}
	_limb.erase(id)
	var left := int(_trees[id][3])
	var i := def.logs - left  # the log given now, from the base
	left -= 1
	_trees[id][3] = left
	if left <= 0:
		_trees[id][0] = STUMP
	return {"logs": 1, "extras": def.extra_drops if i == 0 else []}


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


## {"trees": {id: [state, t_gmin, fall_yaw, logs_left]}, "tree_harvest":
## {id: ready_gmin}} with ids as strings; a falling tree is saved felled.
func to_save() -> Dictionary:
	var trees := {}
	for id: int in _trees:
		var r: Array = (_trees[id] as Array).duplicate()
		if int(r[0]) == FALLING:
			r[0] = FELLED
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
	_limb.clear()
	var trees: Variant = d.get("trees", {})
	if trees is Dictionary:
		for key: String in trees:
			var r: Variant = trees[key]
			if r is Array and (r as Array).size() == 4 and int(r[0]) in [FELLED, STUMP, REMOVED]:
				_trees[int(key)] = [int(r[0]), float(r[1]), float(r[2]), int(r[3])]
	var harvest: Variant = d.get("tree_harvest", {})
	if harvest is Dictionary:
		for key: String in harvest:
			_harvest[int(key)] = float(harvest[key])
