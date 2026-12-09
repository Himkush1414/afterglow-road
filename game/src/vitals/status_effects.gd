class_name StatusEffects
extends RefCounted
## A player's status effects (13 §5, Q-171): one instance per id, each with
## the game minute it ends; applying an active id again resets its end.
## Chance rolls (illness from dirty water or raw food) draw from
## Rng.for_save_key(roll_key + rolls) and count up, so every roll is its own
## reproducible stream. Saved as [{id, ends_gmin}] plus the roll counter
## (04 §3.2 effects). What an effect does comes from its definition in
## the tuning group's defs: duration_gh or duration_s, and optionally
## thirst_drain_mult, hp_per_gh, hp_per_real_s and heal_hp (spread evenly
## over the duration). Numbers: the "effects" tuning group.

const KEYS: Array[String] = ["roll_key", "defs"]
const GMIN_PER_GH := 60.0

var errors: PackedStringArray = []
## Rolls made so far (saved).
var rolls := 0

var _cfg := {}
var _ends := {}  # id (String) -> ends_gmin


## Uses the "effects" tuning group; false with `errors`.
func setup(cfg: Dictionary) -> bool:
	errors.clear()
	for key in KEYS:
		if not cfg.has(key):
			errors.append("effects: missing %s" % key)
	if not errors.is_empty():
		return false
	_cfg = cfg
	return true


## Game minutes `id` lasts by its definition; a real-second duration is
## converted with `gmin_real_s` (real seconds per game minute). 0 unknown.
func duration_gmin(id: String, gmin_real_s: float) -> float:
	var d: Dictionary = (_cfg.defs as Dictionary).get(id, {})
	if d.has("duration_gh"):
		return float(d.duration_gh) * GMIN_PER_GH
	return float(d.get("duration_s", 0.0)) / gmin_real_s


## Starts (or restarts) `id` at `now_gmin` for its defined duration.
func start(id: String, now_gmin: float, gmin_real_s: float) -> void:
	apply(id, now_gmin, duration_gmin(id, gmin_real_s))


## Starts (or restarts) `id` at `now_gmin` for `duration_gmin`.
func apply(id: String, now_gmin: float, duration_gmin: float) -> void:
	_ends[id] = now_gmin + duration_gmin


## Whether `id` is active at `now_gmin`.
func is_active(id: String, now_gmin: float) -> bool:
	return _ends.has(id) and now_gmin < float(_ends[id])


## Game minutes of `id` left at `now_gmin` (0 when not active).
func left_gmin(id: String, now_gmin: float) -> float:
	return maxf(float(_ends.get(id, now_gmin)) - now_gmin, 0.0)


## Ends `id` at once.
func remove(id: String) -> void:
	_ends.erase(id)


## Drops every instance that has ended by `now_gmin`.
func expire(now_gmin: float) -> void:
	for id: String in _ends.keys():
		if not is_active(id, now_gmin):
			_ends.erase(id)


## The active ids at `now_gmin`, sorted.
func active(now_gmin: float) -> Array[String]:
	var out: Array[String] = []
	for id: String in _ends:
		if is_active(id, now_gmin):
			out.append(id)
	out.sort()
	return out


## What the active effects do over the step from `t_gmin` for `dt_gmin`,
## each prorated by the part of the step it covers: thirst_mult (drain
## multiplier), damage_pgh and heal_pgh (health per game hour).
func rates(t_gmin: float, dt_gmin: float, gmin_real_s: float) -> Dictionary:
	var out := {"thirst_mult": 1.0, "damage_pgh": 0.0, "heal_pgh": 0.0}
	if dt_gmin <= 0.0:
		return out
	for id in active(t_gmin):
		var d: Dictionary = (_cfg.defs as Dictionary).get(id, {})
		var part := minf(left_gmin(id, t_gmin), dt_gmin) / dt_gmin
		out.thirst_mult += (float(d.get("thirst_drain_mult", 1.0)) - 1.0) * part
		var per_s := float(d.get("hp_per_real_s", 0.0)) * gmin_real_s * GMIN_PER_GH
		out.damage_pgh += (float(d.get("hp_per_gh", 0.0)) + per_s) * part
		var lasts := duration_gmin(id, gmin_real_s)
		if d.has("heal_hp") and lasts > 0.0:
			out.heal_pgh += float(d.heal_hp) / lasts * GMIN_PER_GH * part
	return out


## True with probability `chance`; each call is the next seeded roll.
func roll(chance: float) -> bool:
	var rng := Rng.for_save_key(int(_cfg.roll_key) + rolls)
	rolls += 1
	return rng.randf() < chance


## [{id, ends_gmin}] sorted by id.
func to_save() -> Array:
	var out := []
	var ids: Array = _ends.keys()
	ids.sort()
	for id: String in ids:
		out.append({"id": id, "ends_gmin": float(_ends[id])})
	return out


## Takes saved instances (well-formed entries only) and the roll counter.
func load_save(entries: Variant, saved_rolls: Variant) -> void:
	_ends.clear()
	if entries is Array:
		for e: Variant in entries:
			if (
				e is Dictionary
				and e.get("id") is String
				and (e.get("ends_gmin") is float or e.get("ends_gmin") is int)
			):
				_ends[e.id] = float(e.ends_gmin)
	rolls = int(saved_rolls) if saved_rolls is int or saved_rolls is float else 0
